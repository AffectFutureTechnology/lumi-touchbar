//
//  ClaudeDesktopStatusService.swift
//  Pock
//
//  Watches the Claude desktop app (com.anthropic.claudefordesktop) through the macOS
//  Accessibility API, the same API VoiceOver uses. It only reads the button labels that
//  are on screen; it never reads chat text, cookies, tokens or files of the app.
//
//  Claude Desktop is an Electron app: its web content only shows up in the accessibility
//  tree after an assistive app sets `AXManualAccessibility = true` on it (Electron's
//  documented switch for third-party assistive tools). Pock does that once per launch.
//
//  What it derives:
//   - generating (a "Stop response" button is on screen) / thinking (a "Thinking" label
//     shows up while generating) / idle, and how long the last reply took
//   - the model name shown on the model picker button
//   - the latest Retry / Copy buttons and the dictation button, so the Touch Bar can press them
//
//  Labels are matched in English and Chinese. If Claude changes them, the bar falls back
//  to keyboard shortcuts and shows "—" for what it can't see; nothing is guessed.
//

import Foundation
import AppKit
import ApplicationServices

internal extension Notification.Name {
	static let claudeDesktopStatusDidUpdate = Notification.Name("io.github.affectfuturetechnology.lumi.claudeDesktopStatusDidUpdate")
	static let claudeDesktopReplyDidFinish = Notification.Name("io.github.affectfuturetechnology.lumi.claudeDesktopReplyDidFinish")
	/// `adapterLooksBroken` flipped (posted on main).
	static let claudeDesktopAdapterHealthDidChange = Notification.Name("io.github.affectfuturetechnology.lumi.claudeDesktopAdapterHealthDidChange")
}

internal enum ClaudeReplyPhase: Equatable {
	/// Claude Desktop isn't running.
	case notRunning
	/// Pock has no Accessibility permission, or the app exposes no readable tree yet.
	case unavailable
	case idle
	case thinking
	case replying

	var isGenerating: Bool { self == .thinking || self == .replying }
}

internal struct ClaudeDesktopSnapshot: Equatable {
	var phase: ClaudeReplyPhase = .notRunning
	/// Start of the current reply (set while `phase.isGenerating`).
	var replyStartedAt: Date?
	var lastReplyDuration: TimeInterval?
	var lastReplyFinishedAt: Date?
	var modelName: String?
	var canStop: Bool = false
	var canRetry: Bool = false
	var canCopy: Bool = false
	var canPickModel: Bool = false
	var canDictate: Bool = false
}

internal enum ClaudeDesktopAction {
	case stop
	case retry
	case copyLastReply
	case pickModel
	case dictate
}

internal final class ClaudeDesktopStatusService {

	static let shared = ClaudeDesktopStatusService()
	static let bundleIdentifier = "com.anthropic.claudefordesktop"

	private var snapshot = ClaudeDesktopSnapshot()

	private let queue = DispatchQueue(label: "io.github.affectfuturetechnology.lumi.claudeDesktopStatus", qos: .utility)
	private var timer: DispatchSourceTimer?
	private var currentInterval: TimeInterval = 0
	private var isStarted = false

	// Accessed on `queue` only.
	private var appElement: AXUIElement?
	private var appPid: pid_t = 0
	private var enabledManualAccessibilityForPid: pid_t = 0
	private var actionElements: [ClaudeDesktopAction: AXUIElement] = [:]
	private var generatingSince: Date?
	private var missedStopPolls = 0
	/// Frontmost polls in a row that saw buttons but none Lumi knows (Claude probably changed its UI).
	private var unrecognizedPolls = 0
	private var lastWindowFound = false
	private var lastButtonCount = 0
	private var reportedBroken = false

	/// True after ~15 s of Claude in front with buttons on screen but none recognized. Read on main.
	private(set) var adapterLooksBroken = false

	private let maxVisitedNodes = 9000

	private init() {}

	// MARK: Lifecycle

	/// Idempotent. Polls only while Claude Desktop is running.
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

	/// Thread-safe copy of the latest snapshot (call from the main thread).
	func currentSnapshot() -> ClaudeDesktopSnapshot {
		return queue.sync { snapshot }
	}

	func pollNow() {
		queue.async { [weak self] in self?.poll() }
	}

	@objc private func workspaceAppsDidChange(_ notification: Notification) {
		guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
			  app.bundleIdentifier == Self.bundleIdentifier else { return }
		queue.async { [weak self] in
			self?.appElement = nil
			self?.poll()
		}
	}

	/// Fast polling while Claude is frontmost or generating, slow otherwise.
	private func reschedule() {
		let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).isEmpty
		let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleIdentifier
		let interval: TimeInterval
		if !running {
			interval = 5.0
		} else if frontmost || snapshot.phase.isGenerating {
			interval = 0.7
		} else {
			interval = 2.0
		}
		guard interval != currentInterval else { return }
		currentInterval = interval
		timer?.cancel()
		let timer = DispatchSource.makeTimerSource(queue: queue)
		timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(150))
		timer.setEventHandler { [weak self] in self?.poll() }
		timer.resume()
		self.timer = timer
	}

	// MARK: Actions

	/// Presses the matching on-screen button. Returns false if it isn't on screen.
	@discardableResult
	func perform(_ action: ClaudeDesktopAction) -> Bool {
		return queue.sync {
			guard let element = actionElements[action] else { return false }
			let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
			if result == .success {
				queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.poll() }
			}
			return result == .success
		}
	}

	// MARK: Polling

	private func poll() {
		defer { reschedule() }
		guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).first else {
			appElement = nil
			actionElements = [:]
			finishReplyIfNeeded(at: Date())
			publish { $0.phase = .notRunning; Self.clearButtons(&$0) }
			return
		}
		guard AXIsProcessTrusted() else {
			actionElements = [:]
			publish { $0.phase = .unavailable; Self.clearButtons(&$0) }
			return
		}
		if appElement == nil || appPid != app.processIdentifier {
			let element = AXUIElementCreateApplication(app.processIdentifier)
			AXUIElementSetMessagingTimeout(element, 0.4)
			appElement = element
			appPid = app.processIdentifier
		}
		guard let appElement = appElement else { return }
		if enabledManualAccessibilityForPid != appPid {
			AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
			enabledManualAccessibilityForPid = appPid
		}

		guard let window = Self.element(appElement, kAXFocusedWindowAttribute)
				?? Self.elements(appElement, kAXWindowsAttribute).first else {
			lastWindowFound = false
			lastButtonCount = 0
			actionElements = [:]
			publish { $0.phase = .unavailable; Self.clearButtons(&$0) }
			return
		}

		let scan = scanWindow(window)
		actionElements = scan.actions
		lastWindowFound = true
		lastButtonCount = scan.buttonCount
		trackAdapterHealth(scan)
		let now = Date()

		var phase: ClaudeReplyPhase = .idle
		if scan.foundStop {
			missedStopPolls = 0
			phase = scan.foundThinking ? .thinking : .replying
			if generatingSince == nil { generatingSince = now }
		} else if generatingSince != nil {
			// Tolerate one missed poll (tree rebuilt while streaming) before calling it done.
			missedStopPolls += 1
			if missedStopPolls >= 2 {
				finishReplyIfNeeded(at: now)
			} else {
				phase = snapshot.phase.isGenerating ? snapshot.phase : .replying
			}
		}
		if !scan.sawAnyButton {
			// Tree not populated yet (Electron needs a moment after AXManualAccessibility).
			phase = generatingSince == nil ? .unavailable : phase
		}

		let started = generatingSince
		publish {
			$0.phase = phase
			$0.replyStartedAt = started
			if let model = scan.modelName { $0.modelName = model }
			$0.canStop = scan.actions[.stop] != nil
			$0.canRetry = scan.actions[.retry] != nil
			$0.canCopy = scan.actions[.copyLastReply] != nil
			$0.canPickModel = scan.actions[.pickModel] != nil
			$0.canDictate = scan.actions[.dictate] != nil
		}
	}

	private func trackAdapterHealth(_ scan: ScanResult) {
		let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleIdentifier
		if scan.modelName != nil || !scan.actions.isEmpty {
			unrecognizedPolls = 0
		} else if frontmost && scan.buttonCount >= 5 {
			unrecognizedPolls += 1
		}
		let broken = unrecognizedPolls >= 20
		guard broken != reportedBroken else { return }
		reportedBroken = broken
		DispatchQueue.main.async {
			self.adapterLooksBroken = broken
			NotificationCenter.default.post(name: .claudeDesktopAdapterHealthDidChange, object: nil)
		}
	}

	/// Polls once now and says, line by line, what Lumi can and can't see in Claude Desktop.
	func selfCheckReport() -> String {
		return queue.sync {
			poll()
			let s = snapshot
			func line(_ ok: Bool, _ key: String, _ detail: String = "") -> String {
				return (ok ? "✅ " : "❌ ") + key.localized + (detail.isEmpty ? "" : "：\(detail)")
			}
			var lines: [String] = []
			let running = s.phase != .notRunning
			lines.append(line(AXIsProcessTrusted(), "claude-self-check.accessibility"))
			lines.append(line(running, "claude-self-check.running"))
			guard running, AXIsProcessTrusted() else { return lines.joined(separator: "\n") }
			lines.append(line(lastWindowFound, "claude-self-check.window"))
			lines.append(line(lastButtonCount > 0, "claude-self-check.buttons", "\(lastButtonCount)"))
			lines.append(line(s.modelName != nil, "claude-self-check.model", s.modelName ?? "—"))
			lines.append(line(s.canStop || s.canRetry || s.canCopy || s.canDictate, "claude-self-check.actions",
							  [s.canStop ? "Stop" : nil, s.canRetry ? "Retry" : nil, s.canCopy ? "Copy" : nil, s.canDictate ? "Dictate" : nil]
								.compactMap { $0 }.joined(separator: " · ")))
			lines.append("")
			lines.append("claude-self-check.note".localized)
			return lines.joined(separator: "\n")
		}
	}

	private func finishReplyIfNeeded(at now: Date) {
		guard let started = generatingSince else { return }
		generatingSince = nil
		missedStopPolls = 0
		// Subtract the grace poll we waited before declaring the reply finished.
		let duration = max(0, now.timeIntervalSince(started) - currentInterval)
		publish {
			$0.lastReplyDuration = duration
			$0.lastReplyFinishedAt = now
			$0.replyStartedAt = nil
		}
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .claudeDesktopReplyDidFinish, object: duration)
			MarqueeAlerts.fire(.claude)
		}
	}

	private func publish(_ change: (inout ClaudeDesktopSnapshot) -> Void) {
		var next = snapshot
		change(&next)
		guard next != snapshot else { return }
		snapshot = next
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .claudeDesktopStatusDidUpdate, object: next)
		}
	}

	private static func clearButtons(_ s: inout ClaudeDesktopSnapshot) {
		s.canStop = false
		s.canRetry = false
		s.canCopy = false
		s.canPickModel = false
		s.canDictate = false
	}

	// MARK: Tree scan

	private struct ScanResult {
		var foundStop = false
		var foundThinking = false
		var sawAnyButton = false
		var buttonCount = 0
		var modelName: String?
		var actions: [ClaudeDesktopAction: AXUIElement] = [:]
	}

	/// Depth-first, in document order, so the *last* Retry / Copy found belongs to the latest reply.
	private func scanWindow(_ window: AXUIElement) -> ScanResult {
		var result = ScanResult()
		var stack: [AXUIElement] = [window]
		var visited = 0
		while let element = stack.popLast(), visited < maxVisitedNodes {
			visited += 1
			let role = Self.string(element, kAXRoleAttribute) ?? ""
			if role == kAXButtonRole as String || role == kAXPopUpButtonRole as String || role == kAXMenuButtonRole as String {
				result.sawAnyButton = true
				result.buttonCount += 1
				classifyButton(element, into: &result)
			} else if role == kAXStaticTextRole as String || role == "AXHeading" || role == kAXGroupRole as String {
				if !result.foundThinking, let text = Self.label(of: element), Self.isThinkingLabel(text) {
					result.foundThinking = true
				}
			}
			let children = Self.elements(element, kAXChildrenAttribute)
			if !children.isEmpty {
				stack.append(contentsOf: children.reversed())
			}
		}
		if !result.foundStop { result.foundThinking = false }
		return result
	}

	private func classifyButton(_ element: AXUIElement, into result: inout ScanResult) {
		guard let raw = Self.label(of: element) else { return }
		let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		let lower = label.lowercased()
		guard !lower.isEmpty, lower.count <= 60 else { return }

		let isVoiceRelated = lower.contains("dictat") || lower.contains("voice") || label.contains("语音") || label.contains("听写")
		if isVoiceRelated {
			if !lower.hasPrefix("stop") && !label.hasPrefix("停止") {
				result.actions[.dictate] = element
			}
			return
		}
		if lower == "stop" || lower.hasPrefix("stop response") || lower.hasPrefix("stop generating")
			|| lower == "stop streaming" || label == "停止" || label.hasPrefix("停止回复") || label.hasPrefix("停止生成") || label.hasPrefix("停止响应") {
			result.foundStop = true
			result.actions[.stop] = element
			return
		}
		if lower == "retry" || lower == "regenerate" || lower.hasPrefix("retry ") || label == "重试" || label == "重新生成" {
			result.actions[.retry] = element // keep the last one
			return
		}
		if lower == "copy" || lower == "copy response" || lower == "copy message" || label == "复制" {
			result.actions[.copyLastReply] = element // keep the last one
			return
		}
		if let model = Self.modelName(in: label) {
			if result.modelName == nil {
				result.modelName = model
				result.actions[.pickModel] = element
			}
		}
	}

	private static func isThinkingLabel(_ text: String) -> Bool {
		let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		return lower.hasPrefix("thinking") || text.hasPrefix("思考中") || text.hasPrefix("正在思考")
	}

	private static let modelRegex: NSRegularExpression? = try? NSRegularExpression(
		pattern: "(Claude\\s+)?(Opus|Sonnet|Haiku|Fable)(\\s+[0-9]+(\\.[0-9]+)*)?",
		options: [.caseInsensitive]
	)

	/// "Opus 4.5", "Sonnet 5", "Haiku 4.5" ... from the model picker label.
	private static func modelName(in label: String) -> String? {
		guard label.count <= 40, let regex = modelRegex else { return nil }
		let range = NSRange(label.startIndex..<label.endIndex, in: label)
		guard let match = regex.firstMatch(in: label, options: [], range: range),
			  let r = Range(match.range, in: label) else { return nil }
		var name = String(label[r]).trimmingCharacters(in: .whitespaces)
		if name.lowercased().hasPrefix("claude ") { name = String(name.dropFirst(7)) }
		return name
	}

	// MARK: AX helpers

	private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
		return value
	}

	private static func string(_ element: AXUIElement, _ name: String) -> String? {
		return attribute(element, name) as? String
	}

	private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
		guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
		return (value as! AXUIElement)
	}

	private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
		return (attribute(element, name) as? [AXUIElement]) ?? []
	}

	private static func label(of element: AXUIElement) -> String? {
		for attr in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute, kAXHelpAttribute] {
			if let value = string(element, attr as String), !value.isEmpty {
				return value
			}
		}
		return nil
	}
}
