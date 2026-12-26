//
//  WorkBuddyStatusService.swift
//  Lumi
//
//  Watches WorkBuddy Domestic (com.tencent.workbuddy.mac) and WorkBuddy International
//  (com.workbuddy.workbuddy-ai) through the macOS Accessibility API (read-only button labels).
//  Never reads chat text, files, cookies or credentials.
//

import Foundation
import AppKit
import ApplicationServices

internal enum WorkBuddyEdition: String, CaseIterable {
	case domestic
	case international

	var bundleIdentifier: String {
		switch self {
		case .domestic: return "com.tencent.workbuddy.mac"
		case .international: return "com.workbuddy.workbuddy-ai"
		}
	}

	var marqueeSource: MarqueeAlertSource {
		switch self {
		case .domestic: return .workbuddyCN
		case .international: return .workbuddyIntl
		}
	}

	var badgeTitle: String {
		switch self {
		case .domestic: return "● WB 办公"
		case .international: return "◈ WB Intl"
		}
	}
}

internal extension Notification.Name {
	static let workBuddyStatusDidUpdate = Notification.Name("io.github.affectfuturetechnology.lumi.workBuddyStatusDidUpdate")
	static let workBuddyTaskDidFinish = Notification.Name("io.github.affectfuturetechnology.lumi.workBuddyTaskDidFinish")
}

internal enum WorkBuddyPhase: Equatable {
	case notRunning
	case unavailable
	case idle
	case running
}

internal struct WorkBuddySnapshot: Equatable {
	var edition: WorkBuddyEdition
	var phase: WorkBuddyPhase = .notRunning
	var modeLabel: String?
	var modelLabel: String?
	var canStop: Bool = false
	var canPickMode: Bool = false
	var canPickModel: Bool = false
}

internal enum WorkBuddyAction: CaseIterable {
	case stop
	case newTask
	case mode
	case model
	case attach
	case artifacts
	case sidebar
	case search
	case settings
}

internal final class WorkBuddyStatusService {

	static let domestic = WorkBuddyStatusService(edition: .domestic)
	static let international = WorkBuddyStatusService(edition: .international)

	static func service(for edition: WorkBuddyEdition) -> WorkBuddyStatusService {
		switch edition {
		case .domestic: return domestic
		case .international: return international
		}
	}

	let edition: WorkBuddyEdition
	var bundleIdentifier: String { return edition.bundleIdentifier }

	private var snapshot: WorkBuddySnapshot
	private let queue: DispatchQueue
	private var timer: DispatchSourceTimer?
	private var currentInterval: TimeInterval = 0
	private var isStarted = false

	// Accessed on `queue` only.
	private var appElement: AXUIElement?
	private var appPid: pid_t = 0
	private var enabledManualAccessibilityForPid: pid_t = 0
	private var actionElements: [WorkBuddyAction: AXUIElement] = [:]
	private var runningSince: Date?
	private var missedStopPolls = 0

	private let maxVisitedNodes = 8000

	private init(edition: WorkBuddyEdition) {
		self.edition = edition
		self.snapshot = WorkBuddySnapshot(edition: edition)
		self.queue = DispatchQueue(label: "io.github.affectfuturetechnology.lumi.workbuddy.\(edition.rawValue)", qos: .utility)
	}

	// MARK: Lifecycle

	func startIfNeeded() {
		guard !isStarted else { return }
		isStarted = true
		let center = NSWorkspace.shared.notificationCenter
		center.addObserver(self, selector: #selector(workspaceAppsDidChange(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
		center.addObserver(self, selector: #selector(workspaceAppsDidChange(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
		center.addObserver(self, selector: #selector(workspaceAppsDidChange(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
		queue.async { [weak self] in self?.reschedule() }
	}

	func stop() {
		guard isStarted else { return }
		isStarted = false
		NSWorkspace.shared.notificationCenter.removeObserver(self)
		queue.async { [weak self] in
			self?.timer?.cancel()
			self?.timer = nil
			self?.currentInterval = 0
		}
	}

	func currentSnapshot() -> WorkBuddySnapshot {
		return queue.sync { snapshot }
	}

	func pollNow() {
		queue.async { [weak self] in self?.poll() }
	}

	/// Presses the live Accessibility button if recognized; otherwise falls back to keyboard shortcut.
	func perform(_ action: WorkBuddyAction) {
		queue.async { [weak self] in
			guard let self = self else { return }
			if let element = self.actionElements[action],
			   AXUIElementPerformAction(element, kAXPressAction as CFString) == .success {
				return
			}
			DispatchQueue.main.async {
				self.sendFallbackShortcut(for: action)
			}
		}
	}

	private func sendFallbackShortcut(for action: WorkBuddyAction) {
		switch action {
		case .stop:
			KeyStroke.send(keyCode: 0x35, flags: []) // Esc
		case .newTask:
			KeyStroke.send(keyCode: 0x2D, flags: .maskCommand) // ⌘N
		case .mode:
			KeyStroke.send(keyCode: 0x30, flags: .maskShift) // ⇧Tab
		case .model:
			KeyStroke.send(keyCode: 0x2E, flags: [.maskCommand, .maskShift]) // ⇧⌘M
		case .attach:
			KeyStroke.send(keyCode: 0x1F, flags: .maskCommand) // ⌘O
		case .artifacts:
			KeyStroke.send(keyCode: 0x0E, flags: [.maskCommand, .maskShift]) // ⇧⌘E
		case .sidebar:
			KeyStroke.send(keyCode: 0x0B, flags: .maskCommand) // ⌘B
		case .search:
			KeyStroke.send(keyCode: 0x28, flags: .maskCommand) // ⌘K
		case .settings:
			KeyStroke.send(keyCode: 0x2B, flags: .maskCommand) // ⌘,
		}
	}

	@objc private func workspaceAppsDidChange(_ notification: Notification) {
		guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
			  app.bundleIdentifier == bundleIdentifier else { return }
		queue.async { [weak self] in
			self?.appElement = nil
			self?.poll()
		}
	}

	private func reschedule() {
		let running = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
		let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleIdentifier
		let interval: TimeInterval
		if !running {
			interval = 5.0
		} else if frontmost || snapshot.phase == .running {
			interval = 0.8
		} else {
			interval = 2.2
		}
		guard interval != currentInterval else { return }
		currentInterval = interval
		timer?.cancel()
		let timer = DispatchSource.makeTimerSource(queue: queue)
		timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(200))
		timer.setEventHandler { [weak self] in self?.poll() }
		timer.resume()
		self.timer = timer
	}

	private func poll() {
		reschedule()
		guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
			appElement = nil
			appPid = 0
			actionElements.removeAll()
			runningSince = nil
			missedStopPolls = 0
			publish {
				$0.phase = .notRunning
				$0.canStop = false
				$0.canPickMode = false
				$0.canPickModel = false
			}
			return
		}
		guard AXIsProcessTrusted() else {
			actionElements.removeAll()
			publish {
				$0.phase = .unavailable
				$0.canStop = false
			}
			return
		}
		if appElement == nil || appPid != app.processIdentifier {
			let element = AXUIElementCreateApplication(app.processIdentifier)
			appElement = element
			appPid = app.processIdentifier
			if enabledManualAccessibilityForPid != app.processIdentifier {
				AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
				enabledManualAccessibilityForPid = app.processIdentifier
			}
		}
		guard let element = appElement, let window = primaryWindow(of: element) else {
			actionElements.removeAll()
			publish { $0.phase = .unavailable; $0.canStop = false }
			return
		}

		let scan = scanWindow(window)
		actionElements = scan.actions
		let now = Date()

		var phase: WorkBuddyPhase = .idle
		if scan.foundStop {
			missedStopPolls = 0
			phase = .running
			if runningSince == nil { runningSince = now }
		} else if runningSince != nil {
			missedStopPolls += 1
			if missedStopPolls >= 2 {
				finishTaskIfNeeded(at: now)
			} else {
				phase = .running
			}
		}
		if !scan.sawAnyButton {
			phase = runningSince == nil ? .unavailable : phase
		}

		publish {
			$0.phase = phase
			if let mode = scan.modeLabel { $0.modeLabel = mode }
			if let model = scan.modelLabel { $0.modelLabel = model }
			$0.canStop = scan.actions[.stop] != nil
			$0.canPickMode = scan.actions[.mode] != nil
			$0.canPickModel = scan.actions[.model] != nil
		}
	}

	private func finishTaskIfNeeded(at now: Date) {
		guard let started = runningSince else { return }
		runningSince = nil
		missedStopPolls = 0
		let duration = max(0, now.timeIntervalSince(started) - currentInterval)
		let edition = self.edition
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .workBuddyTaskDidFinish, object: edition, userInfo: ["duration": duration])
			MarqueeAlerts.fire(edition.marqueeSource)
		}
	}

	private func publish(_ change: (inout WorkBuddySnapshot) -> Void) {
		var next = snapshot
		change(&next)
		guard next != snapshot else { return }
		snapshot = next
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .workBuddyStatusDidUpdate, object: next)
		}
	}

	// MARK: Read-only AX tree scan

	private struct ScanResult {
		var foundStop = false
		var sawAnyButton = false
		var modeLabel: String?
		var modelLabel: String?
		var actions: [WorkBuddyAction: AXUIElement] = [:]
	}

	private func scanWindow(_ window: AXUIElement) -> ScanResult {
		var result = ScanResult()
		var stack: [AXUIElement] = [window]
		var visited = 0

		while let node = stack.popLast(), visited < maxVisitedNodes {
			visited += 1
			let role = axString(node, kAXRoleAttribute) ?? ""
			let isInteractive = role == (kAXButtonRole as String)
				|| role == (kAXPopUpButtonRole as String)
				|| role == (kAXMenuButtonRole as String)

			if isInteractive {
				result.sawAnyButton = true
				let label = combinedLabel(of: node)
				if !label.isEmpty {
					classify(node: node, label: label, into: &result)
				}
			}

			let kids = axChildren(node)
			if !kids.isEmpty {
				for child in kids.reversed() {
					stack.append(child)
				}
			}
		}
		return result
	}

	private func classify(node: AXUIElement, label: String, into result: inout ScanResult) {
		let lower = label.lowercased()

		if matchesStop(lower) {
			result.foundStop = true
			result.actions[.stop] = node
			return
		}
		if result.actions[.newTask] == nil && matchesNewTask(lower) {
			result.actions[.newTask] = node
			return
		}
		if result.actions[.model] == nil, let modelName = extractModelName(raw: label, lower: lower) {
			result.actions[.model] = node
			result.modelLabel = modelName
			return
		}
		if result.actions[.mode] == nil, let modeName = extractModeName(raw: label, lower: lower) {
			result.actions[.mode] = node
			result.modeLabel = modeName
			return
		}
		if result.actions[.attach] == nil && matchesAttach(lower) {
			result.actions[.attach] = node
			return
		}
		if result.actions[.artifacts] == nil && matchesArtifacts(lower) {
			result.actions[.artifacts] = node
			return
		}
		if result.actions[.sidebar] == nil && matchesSidebar(lower) {
			result.actions[.sidebar] = node
			return
		}
		if result.actions[.search] == nil && matchesSearch(lower) {
			result.actions[.search] = node
			return
		}
		if result.actions[.settings] == nil && matchesSettings(lower) {
			result.actions[.settings] = node
		}
	}

	private func matchesStop(_ s: String) -> Bool {
		let exact = ["stop", "cancel", "abort", "停止", "停止生成", "停止回复", "终止", "中断"]
		if exact.contains(s) { return true }
		return s.contains("stop generat") || s.contains("stop respons") || s.contains("停止生成") || s.contains("停止任务")
	}

	private func matchesNewTask(_ s: String) -> Bool {
		return s == "新任务" || s == "新建任务" || s == "新对话" || s == "新建对话"
			|| s == "new task" || s == "new chat" || s == "new conversation"
	}

	private func matchesAttach(_ s: String) -> Bool {
		return s.contains("上传") || s.contains("附件") || s.contains("添加文件")
			|| s == "attach" || s.contains("attach file") || s.contains("upload")
	}

	private func matchesArtifacts(_ s: String) -> Bool {
		return s.contains("产物") || s.contains("工作区") || s.contains("文件预览")
			|| s.contains("artifact") || s.contains("workspace")
	}

	private func matchesSidebar(_ s: String) -> Bool {
		return s.contains("侧边栏") || s.contains("收起侧边") || s.contains("展开侧边")
			|| s.contains("sidebar") || s.contains("toggle side")
	}

	private func matchesSearch(_ s: String) -> Bool {
		return s == "搜索" || s == "查找" || s == "search" || s.contains("搜索任务") || s.contains("search tasks")
	}

	private func matchesSettings(_ s: String) -> Bool {
		return s == "设置" || s == "系统设置" || s == "偏好设置" || s == "settings" || s == "preferences"
	}

	private func extractModelName(raw: String, lower: String) -> String? {
		let hints = ["claude", "opus", "sonnet", "gpt", "gemini", "deepseek", "hunyuan", "混元", "glm", "qwen", "模型", "model"]
		guard hints.contains(where: { lower.contains($0) }) else { return nil }
		let cleaned = raw
			.replacingOccurrences(of: "模型：", with: "")
			.replacingOccurrences(of: "模型:", with: "")
			.replacingOccurrences(of: "Model:", with: "")
			.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !cleaned.isEmpty, cleaned.count <= 24 else { return nil }
		return cleaned
	}

	private func extractModeName(raw: String, lower: String) -> String? {
		let known: [(String, String)] = [
			("craft", "Craft"),
			("plan", "Plan"),
			("ask", "Ask"),
			("agent", "Agent"),
			("办公", "办公"),
			("深度研究", "研究"),
			("专家", "专家"),
			("问答", "问答"),
			("规划", "规划")
		]
		for (needle, display) in known where lower.contains(needle) && raw.count <= 18 {
			return display
		}
		return nil
	}

	private func primaryWindow(of app: AXUIElement) -> AXUIElement? {
		var value: CFTypeRef?
		if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
		   let win = value {
			return (win as! AXUIElement)
		}
		if AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value) == .success,
		   let win = value {
			return (win as! AXUIElement)
		}
		if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
		   let list = value as? [AXUIElement], let first = list.first {
			return first
		}
		return nil
	}

	private func combinedLabel(of element: AXUIElement) -> String {
		for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
			if let text = axString(element, attr)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
				return text
			}
		}
		return ""
	}

	private func axString(_ element: AXUIElement, _ attribute: String) -> String? {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
		return value as? String
	}

	private func axChildren(_ element: AXUIElement) -> [AXUIElement] {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
		return value as? [AXUIElement] ?? []
	}
}
