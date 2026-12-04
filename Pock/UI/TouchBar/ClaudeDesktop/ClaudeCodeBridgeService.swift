//
//  ClaudeCodeBridgeService.swift
//  Pock
//
//  Read-only view of the files written by `scripts/claude-touchbar-bridge.sh`
//  (installed into Claude Code's hooks + status line by `scripts/install-claude-bridge.sh`):
//
//    ~/Library/Application Support/Pock/ClaudeBridge/statusline/<session>.json
//        The status line JSON: model, context_window, rate_limits (5h / 7d).
//    ~/Library/Application Support/Pock/ClaudeBridge/sessions/<session>.json
//        The last hook event of that session (hook_event_name, notification_type, cwd ...).
//    ~/Library/Application Support/Pock/ClaudeBridge/sessions/<session>.env
//        bundle=<app that runs it>, term=<TERM_PROGRAM>, pid=<Claude Code pid>.
//
//  Nothing here reads credentials, and nothing writes outside Pock's own folder.
//

import Foundation
import AppKit

internal extension Notification.Name {
	static let claudeCodeBridgeDidUpdate = Notification.Name("com.pigigaldi.pock.claudeCodeBridgeDidUpdate")
}

internal struct ClaudeRateWindow: Equatable {
	/// 0...100, as reported by Claude Code.
	let usedPercentage: Double
	let resetsAt: Date?

	var usedFraction: Double { min(max(usedPercentage / 100.0, 0), 1) }

	/// "42m", "3h12m", "2d5h". Nil when no reset time is known.
	func countdown(now: Date = Date()) -> String? {
		guard let resetsAt = resetsAt else { return nil }
		let seconds = max(0, Int(resetsAt.timeIntervalSince(now)))
		let minutes = seconds / 60
		if minutes < 60 { return "\(max(minutes, 1))m" }
		let hours = minutes / 60
		if hours < 24 { return "\(hours)h\(String(format: "%02d", minutes % 60))m" }
		return "\(hours / 24)d\(hours % 24)h"
	}
}

internal enum ClaudeCodeSessionState: Equatable {
	case running
	case waitingForPermission
	case idle
}

internal struct ClaudeCodeSession: Equatable {
	let id: String
	let cwd: String?
	let state: ClaudeCodeSessionState
	let lastEventAt: Date
	/// App that launched Claude Code (`__CFBundleIdentifier`), e.g. com.apple.Terminal,
	/// com.googlecode.iterm2, com.microsoft.VSCode, com.anthropic.claudefordesktop.
	let hostBundleIdentifier: String?
	let pid: pid_t?
	let contextUsedPercentage: Double?

	var projectName: String {
		guard let cwd = cwd, !cwd.isEmpty else { return String(id.prefix(6)) }
		return (cwd as NSString).lastPathComponent
	}
}

internal struct ClaudeCodeBridgeSnapshot: Equatable {
	/// True once the bridge folder exists (the install script has been run).
	var isBridgeInstalled: Bool = false
	var fiveHour: ClaudeRateWindow?
	var sevenDay: ClaudeRateWindow?
	/// When Claude Code last refreshed the rate limits (file mtime).
	var rateLimitsUpdatedAt: Date?
	var latestModelName: String?
	/// Context usage of the most recently active session.
	var latestContextPercentage: Double?
	var latestContextSessionName: String?
	var sessions: [ClaudeCodeSession] = []

	var runningCount: Int { sessions.filter { $0.state == .running }.count }
	var waitingForPermissionCount: Int { sessions.filter { $0.state == .waitingForPermission }.count }
}

internal final class ClaudeCodeBridgeService {

	static let shared = ClaudeCodeBridgeService()

	static var rootURL: URL {
		let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
		return support.appendingPathComponent("Pock/ClaudeBridge", isDirectory: true)
	}

	private var snapshot = ClaudeCodeBridgeSnapshot()

	private let queue = DispatchQueue(label: "com.pigigaldi.pock.claudeCodeBridge", qos: .utility)
	private var timer: DispatchSourceTimer?
	private var consumers: Int = 0

	/// Sessions without any event for this long are hidden even if their process is alive.
	private let idleSessionTTL: TimeInterval = 6 * 3600
	/// A "running" session that went quiet this long without a Stop is shown as idle.
	private let runningQuietTTL: TimeInterval = 20 * 60

	private init() {}

	// MARK: Lifecycle (reference counted so several bars can share one reader)

	func start() {
		queue.async { [weak self] in
			guard let self = self else { return }
			self.consumers += 1
			guard self.timer == nil else {
				self.reload()
				return
			}
			let timer = DispatchSource.makeTimerSource(queue: self.queue)
			timer.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(300))
			timer.setEventHandler { [weak self] in self?.reload() }
			timer.resume()
			self.timer = timer
		}
	}

	func stop() {
		queue.async { [weak self] in
			guard let self = self else { return }
			self.consumers = max(0, self.consumers - 1)
			if self.consumers == 0 {
				self.timer?.cancel()
				self.timer = nil
			}
		}
	}

	/// Thread-safe copy of the latest snapshot (call from the main thread).
	func currentSnapshot() -> ClaudeCodeBridgeSnapshot {
		return queue.sync { snapshot }
	}

	func reloadNow() {
		queue.async { [weak self] in self?.reload() }
	}

	// MARK: Reading

	private func reload() {
		let next = readSnapshot()
		guard next != snapshot else { return }
		snapshot = next
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .claudeCodeBridgeDidUpdate, object: next)
		}
	}

	private func readSnapshot() -> ClaudeCodeBridgeSnapshot {
		let fm = FileManager.default
		let root = Self.rootURL
		var result = ClaudeCodeBridgeSnapshot()
		var isDir: ObjCBool = false
		guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
			return result
		}
		result.isBridgeInstalled = true
		let now = Date()

		// Status line files: rate limits + model from the freshest file that has them,
		// context usage per session.
		var contextBySession: [String: Double] = [:]
		var newestRate: (Date, ClaudeRateWindow?, ClaudeRateWindow?)?
		var newestModel: (Date, String)?
		for (url, mtime) in jsonFiles(in: root.appendingPathComponent("statusline")) {
			guard let json = readJSON(url) else { continue }
			let sessionId = url.deletingPathExtension().lastPathComponent
			if let ctx = json["context_window"] as? [String: Any],
			   let used = number(ctx["used_percentage"]) {
				contextBySession[sessionId] = used
			}
			if let model = json["model"] as? [String: Any],
			   let name = model["display_name"] as? String, !name.isEmpty,
			   newestModel == nil || mtime > newestModel!.0 {
				newestModel = (mtime, name)
			}
			if let limits = json["rate_limits"] as? [String: Any],
			   newestRate == nil || mtime > newestRate!.0 {
				let five = rateWindow(limits["five_hour"], now: now)
				let seven = rateWindow(limits["seven_day"], now: now)
				if five != nil || seven != nil {
					newestRate = (mtime, five, seven)
				}
			}
		}
		if let rate = newestRate {
			result.rateLimitsUpdatedAt = rate.0
			result.fiveHour = rate.1
			result.sevenDay = rate.2
		}
		result.latestModelName = newestModel?.1

		// Session files: last hook event per session.
		var sessions: [ClaudeCodeSession] = []
		let sessionsDir = root.appendingPathComponent("sessions")
		for (url, mtime) in jsonFiles(in: sessionsDir) {
			guard now.timeIntervalSince(mtime) < idleSessionTTL,
				  let json = readJSON(url) else { continue }
			let id = url.deletingPathExtension().lastPathComponent
			let env = readEnv(sessionsDir.appendingPathComponent("\(id).env"))
			let pid = env["pid"].flatMap { pid_t($0) }
			if let pid = pid, pid > 1, kill(pid, 0) != 0, errno == ESRCH {
				continue // Claude Code process is gone (closed without SessionEnd).
			}
			var state = Self.state(forEvent: json)
			if state == .running, now.timeIntervalSince(mtime) > runningQuietTTL {
				state = .idle
			}
			let host = env["bundle"].flatMap { $0.isEmpty ? nil : $0 }
			sessions.append(ClaudeCodeSession(
				id: id,
				cwd: json["cwd"] as? String,
				state: state,
				lastEventAt: mtime,
				hostBundleIdentifier: host,
				pid: pid,
				contextUsedPercentage: contextBySession[id]
			))
		}
		sessions.sort { $0.lastEventAt > $1.lastEventAt }
		result.sessions = sessions

		if let latest = sessions.first(where: { $0.contextUsedPercentage != nil }) {
			result.latestContextPercentage = latest.contextUsedPercentage
			result.latestContextSessionName = latest.projectName
		}
		return result
	}

	private static func state(forEvent json: [String: Any]) -> ClaudeCodeSessionState {
		let event = json["hook_event_name"] as? String ?? ""
		switch event {
		case "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "SubagentStart", "PreCompact", "PostCompact":
			return .running
		case "PermissionRequest":
			return .waitingForPermission
		case "Notification":
			let type = (json["notification_type"] as? String) ?? (json["matcher"] as? String) ?? ""
			let message = ((json["message"] as? String) ?? "").lowercased()
			if type == "permission_prompt" || type == "elicitation_dialog" || type == "agent_needs_input"
				|| (type.isEmpty && message.contains("permission")) {
				return .waitingForPermission
			}
			return .idle
		default:
			// SessionStart, Stop, StopFailure, idle notifications ...
			return .idle
		}
	}

	// MARK: Helpers

	private func jsonFiles(in dir: URL) -> [(URL, Date)] {
		let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
		guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
			return []
		}
		return urls.compactMap { url in
			guard url.pathExtension == "json",
				  let values = try? url.resourceValues(forKeys: Set(keys)),
				  values.isRegularFile == true else { return nil }
			return (url, values.contentModificationDate ?? .distantPast)
		}
	}

	private func readJSON(_ url: URL) -> [String: Any]? {
		guard let data = try? Data(contentsOf: url), data.count < 512 * 1024 else { return nil }
		return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
	}

	private func readEnv(_ url: URL) -> [String: String] {
		guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
		var result: [String: String] = [:]
		for line in text.split(separator: "\n") {
			let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
			guard parts.count == 2 else { continue }
			result[String(parts[0])] = String(parts[1])
		}
		return result
	}

	private func number(_ value: Any?) -> Double? {
		if let n = value as? NSNumber { return n.doubleValue }
		if let s = value as? String { return Double(s) }
		return nil
	}

	private func rateWindow(_ value: Any?, now: Date) -> ClaudeRateWindow? {
		guard let dict = value as? [String: Any], let used = number(dict["used_percentage"]) else { return nil }
		var resetsAt: Date?
		if let epoch = number(dict["resets_at"]) {
			resetsAt = Date(timeIntervalSince1970: epoch)
		} else if let iso = dict["resets_at"] as? String {
			resetsAt = ISO8601DateFormatter().date(from: iso)
		}
		if let reset = resetsAt, reset < now {
			// Window already reset since Claude Code last reported it.
			return ClaudeRateWindow(usedPercentage: 0, resetsAt: nil)
		}
		return ClaudeRateWindow(usedPercentage: used, resetsAt: resetsAt)
	}
}
