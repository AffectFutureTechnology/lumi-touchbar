//
//  ClaudeDesktopTouchBarController.swift
//  Pock
//
//  Touch Bar shown while Claude Desktop (com.anthropic.claudefordesktop) is frontmost.
//  Replaces the old Claude profile of AIQuickBarTouchBarController.
//
//  [esc] [Dock] [Status] [Model · 5h/7d] [Code ▶n ⚠n] [Ctx %] [actions that fit the status]
//
//  Data sources (all read-only):
//   - Status, model name, Retry/Copy/Dictation buttons: ClaudeDesktopStatusService (Accessibility)
//   - 5h / 7d usage + reset, Claude Code sessions, context %: ClaudeCodeBridgeService
//     (files written by scripts/claude-touchbar-bridge.sh from Claude Code's hooks / status line)
//

import Cocoa
import PockKit

private extension NSTouchBarItem.Identifier {
	static let claudeEscape = NSTouchBarItem.Identifier("com.pigigaldi.pock.claude.escape")
	static let claudeBackToDock = NSTouchBarItem.Identifier("com.pigigaldi.pock.claude.backToDock")
	static let claudePanel = NSTouchBarItem.Identifier("com.pigigaldi.pock.claude.panel")
}

private enum ClaudePalette {
	static let accent = NSColor(calibratedRed: 0.85, green: 0.47, blue: 0.34, alpha: 1.0)
	static let cardBackground = NSColor(white: 0.21, alpha: 1.0)
	static let green = NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0)
	static let orange = NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)
	static let red = NSColor(calibratedRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
	static let blue = NSColor(calibratedRed: 0.39, green: 0.65, blue: 1.0, alpha: 1.0)
	static let purple = NSColor(calibratedRed: 0.70, green: 0.52, blue: 1.0, alpha: 1.0)
	static let grey = NSColor(white: 0.55, alpha: 1.0)
	static let subText = NSColor(white: 0.65, alpha: 1.0)
	static let separator = NSColor(white: 0.45, alpha: 1.0)

	/// Used-percentage colour: green < 50%, orange < 80%, red otherwise.
	static func usage(_ fraction: Double) -> NSColor {
		if fraction >= 0.80 { return red }
		if fraction >= 0.50 { return orange }
		return green
	}
}

/// Rounded progress bar (same look as the Antigravity cards).
private final class ClaudeProgressBarView: NSView {
	var progress: CGFloat = 0 { didSet { needsDisplay = true } }
	var fillColor: NSColor = ClaudePalette.green { didSet { needsDisplay = true } }
	var trackColor: NSColor = NSColor(white: 1.0, alpha: 0.16) { didSet { needsDisplay = true } }

	override var isFlipped: Bool { true }

	override func draw(_ dirtyRect: NSRect) {
		let radius = bounds.height / 2.0
		trackColor.setFill()
		NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
		let clamped = min(max(progress, 0), 1)
		guard clamped > 0.005 else { return }
		let width = min(max(bounds.height, bounds.width * clamped), bounds.width)
		fillColor.setFill()
		NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height), xRadius: radius, yRadius: radius).fill()
	}
}

/// Card in the Antigravity style: dot + title + right-aligned value on top, 0-2 bars at the bottom.
private final class ClaudeCardView: NSView {

	private let dotView = NSView()
	private let titleLabel = NSTextField(labelWithString: "")
	private let valueLabel = NSTextField(labelWithString: "")
	private let leftBar = ClaudeProgressBarView()
	private let rightBar = ClaudeProgressBarView()
	private var singleBarConstraint: NSLayoutConstraint!
	private var splitBarConstraints: [NSLayoutConstraint] = []

	var onTap: (() -> Void)?

	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		setupUI()
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	private func setupUI() {
		wantsLayer = true
		layer?.cornerRadius = 6
		layer?.backgroundColor = ClaudePalette.cardBackground.cgColor

		dotView.wantsLayer = true
		dotView.layer?.cornerRadius = 3
		dotView.translatesAutoresizingMaskIntoConstraints = false

		titleLabel.font = .systemFont(ofSize: 10.0, weight: .semibold)
		titleLabel.textColor = .white
		titleLabel.lineBreakMode = .byTruncatingTail
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		valueLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		valueLabel.textColor = .white
		valueLabel.alignment = .right
		valueLabel.lineBreakMode = .byTruncatingTail
		valueLabel.translatesAutoresizingMaskIntoConstraints = false

		leftBar.translatesAutoresizingMaskIntoConstraints = false
		rightBar.translatesAutoresizingMaskIntoConstraints = false

		[dotView, titleLabel, valueLabel, leftBar, rightBar].forEach { addSubview($0) }

		titleLabel.setContentCompressionResistancePriority(.defaultHigh + 1, for: .horizontal)
		valueLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

		singleBarConstraint = leftBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
		splitBarConstraints = [
			rightBar.leadingAnchor.constraint(equalTo: leftBar.trailingAnchor, constant: 4),
			rightBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
			rightBar.widthAnchor.constraint(equalTo: leftBar.widthAnchor)
		]

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 30),

			dotView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			dotView.topAnchor.constraint(equalTo: topAnchor, constant: 7),
			dotView.widthAnchor.constraint(equalToConstant: 6),
			dotView.heightAnchor.constraint(equalToConstant: 6),

			titleLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 4),
			titleLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			valueLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 3),
			valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
			valueLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			leftBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			leftBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			leftBar.heightAnchor.constraint(equalToConstant: 4),
			rightBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			rightBar.heightAnchor.constraint(equalToConstant: 4)
		])
		setBars([])

		addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(handleTap)))
	}

	@objc private func handleTap() {
		onTap?()
	}

	func set(dot: NSColor, title: String, value: NSAttributedString) {
		dotView.layer?.backgroundColor = dot.cgColor
		if titleLabel.stringValue != title { titleLabel.stringValue = title }
		valueLabel.attributedStringValue = value
	}

	func setBackground(_ color: NSColor, border: NSColor? = nil) {
		layer?.backgroundColor = color.cgColor
		layer?.borderWidth = border == nil ? 0 : 1
		layer?.borderColor = border?.cgColor
	}

	/// 0, 1 or 2 bars: (fraction, colour).
	func setBars(_ bars: [(CGFloat, NSColor)], track: NSColor = NSColor(white: 1.0, alpha: 0.16)) {
		leftBar.isHidden = bars.isEmpty
		rightBar.isHidden = bars.count < 2
		if bars.count >= 2 {
			singleBarConstraint.isActive = false
			NSLayoutConstraint.activate(splitBarConstraints)
		} else {
			NSLayoutConstraint.deactivate(splitBarConstraints)
			singleBarConstraint.isActive = true
		}
		if let first = bars.first {
			leftBar.progress = first.0
			leftBar.fillColor = first.1
			leftBar.trackColor = track
		}
		if bars.count >= 2 {
			rightBar.progress = bars[1].0
			rightBar.fillColor = bars[1].1
			rightBar.trackColor = track
		}
	}
}

/// Claude Desktop panel.
internal final class ClaudeDesktopTouchBarController: AIOverlayTouchBarController {

	static func handles(_ bundleIdentifier: String?) -> Bool {
		return bundleIdentifier == ClaudeDesktopStatusService.bundleIdentifier
	}

	private enum QuickAction: String {
		case newChat, stop, retry, copy, model, voice
	}

	// Card widths, sized for the ~716pt budget with the Control Strip.
	private enum Width {
		static let status: CGFloat = 92
		static let quota: CGFloat = 196
		static let code: CGFloat = 66
		static let context: CGFloat = 62
		static let iconButton: CGFloat = 34
		static let stopButton: CGFloat = 92
	}

	private var desktop = ClaudeDesktopSnapshot()
	private var bridge = ClaudeCodeBridgeSnapshot()

	private var panelStack: NSStackView?
	private let statusCard = ClaudeCardView(frame: .zero)
	private let quotaCard = ClaudeCardView(frame: .zero)
	private let codeCard = ClaudeCardView(frame: .zero)
	private let contextCard = ClaudeCardView(frame: .zero)
	private let actionsStack = NSStackView(frame: .zero)
	private var layoutKey: String?
	private var actionsKey: String?

	private var tickTimer: Timer?
	private var isBridgeReaderStarted = false
	private var lastJumpedSessionId: String?

	override func didLoad() {
		super.didLoad()
		activeBundleIdentifier = ClaudeDesktopStatusService.bundleIdentifier
		setupCards()
		ClaudeDesktopStatusService.shared.startIfNeeded()
		NotificationCenter.default.addObserver(self, selector: #selector(desktopStatusDidUpdate(_:)), name: .claudeDesktopStatusDidUpdate, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(bridgeDidUpdate(_:)), name: .claudeCodeBridgeDidUpdate, object: nil)
	}

	deinit {
		tickTimer?.invalidate()
		if isBridgeReaderStarted {
			ClaudeCodeBridgeService.shared.stop()
		}
	}

	override func overlayDidPresent() {
		if !isBridgeReaderStarted {
			isBridgeReaderStarted = true
			ClaudeCodeBridgeService.shared.start()
		}
		desktop = ClaudeDesktopStatusService.shared.currentSnapshot()
		bridge = ClaudeCodeBridgeService.shared.currentSnapshot()
		ClaudeDesktopStatusService.shared.pollNow()
		startTickTimer()
		render()
	}

	override func minimize() {
		stopLiveUpdates()
		super.minimize()
	}

	override func dismiss() {
		stopLiveUpdates()
		super.dismiss()
	}

	private func stopLiveUpdates() {
		tickTimer?.invalidate()
		tickTimer = nil
		if isBridgeReaderStarted {
			isBridgeReaderStarted = false
			ClaudeCodeBridgeService.shared.stop()
		}
	}

	private func startTickTimer() {
		tickTimer?.invalidate()
		let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
			self?.render()
		}
		RunLoop.main.add(timer, forMode: .common)
		tickTimer = timer
	}

	@objc private func desktopStatusDidUpdate(_ notification: Notification) {
		if let snapshot = notification.object as? ClaudeDesktopSnapshot {
			desktop = snapshot
			render()
		}
	}

	@objc private func bridgeDidUpdate(_ notification: Notification) {
		if let snapshot = notification.object as? ClaudeCodeBridgeSnapshot {
			bridge = snapshot
			render()
		}
	}

	// MARK: Touch Bar

	override func makeTouchBar() -> NSTouchBar? {
		let bar = NSTouchBar()
		bar.delegate = self
		bar.defaultItemIdentifiers = [.claudeEscape, .claudeBackToDock, .claudePanel]
		return bar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		switch identifier {
		case .claudeEscape:
			return makeEscapeItem(.claudeEscape)
		case .claudeBackToDock:
			return makeBackToDockItem(.claudeBackToDock)
		case .claudePanel:
			let item = NSCustomTouchBarItem(identifier: .claudePanel)
			let stack = NSStackView(frame: .zero)
			stack.orientation = .horizontal
			stack.alignment = .centerY
			stack.distribution = .fill
			stack.spacing = 5
			stack.translatesAutoresizingMaskIntoConstraints = false
			stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
			panelStack = stack
			layoutKey = nil
			actionsKey = nil
			item.view = stack
			render()
			return item
		default:
			return nil
		}
	}

	private func setupCards() {
		let widths: [(NSView, CGFloat)] = [
			(statusCard, Width.status), (quotaCard, Width.quota),
			(codeCard, Width.code), (contextCard, Width.context)
		]
		for (card, width) in widths {
			card.translatesAutoresizingMaskIntoConstraints = false
			card.widthAnchor.constraint(equalToConstant: width).isActive = true
		}
		actionsStack.orientation = .horizontal
		actionsStack.alignment = .centerY
		actionsStack.spacing = 4
		actionsStack.translatesAutoresizingMaskIntoConstraints = false
		actionsStack.heightAnchor.constraint(equalToConstant: 30).isActive = true

		statusCard.onTap = { ClaudeDesktopStatusService.shared.pollNow() }
		quotaCard.onTap = { ClaudeCodeBridgeService.shared.reloadNow() }
		codeCard.onTap = { [weak self] in self?.jumpToClaudeCodeSession() }
		contextCard.onTap = { [weak self] in self?.jumpToClaudeCodeSession() }
	}

	// MARK: Rendering

	private func render() {
		guard let stack = panelStack else { return }
		let now = Date()

		renderStatus(now: now)
		let module = AIModuleRegistry.shared.claudeDesktop
		let showQuota = module.setting("showQuota")
		let showCode = bridge.isBridgeInstalled && module.setting("showCode")
		let showContext = bridge.latestContextPercentage != nil && module.setting("showContext")
		if showQuota { renderQuota(now: now) }
		if showCode { renderCode() }
		if showContext { renderContext() }

		var views: [NSView] = [statusCard]
		if showQuota { views.append(quotaCard) }
		if showCode { views.append(codeCard) }
		if showContext { views.append(contextCard) }
		views.append(actionsStack)
		let key = "\(showQuota)-\(showCode)-\(showContext)"
		if key != layoutKey {
			layoutKey = key
			stack.arrangedSubviews.forEach { view in
				stack.removeArrangedSubview(view)
				view.removeFromSuperview()
			}
			views.forEach { stack.addArrangedSubview($0) }
		}
		renderActions()
	}

	private func renderStatus(now: Date) {
		let primary = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		let sub = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .regular)
		func text(_ s: String, color: NSColor = .white, font: NSFont? = nil) -> NSAttributedString {
			return NSAttributedString(string: s, attributes: [.font: font ?? primary, .foregroundColor: color])
		}
		switch desktop.phase {
		case .notRunning:
			statusCard.set(dot: ClaudePalette.grey, title: "Claude", value: text("未运行", color: ClaudePalette.subText, font: sub))
		case .unavailable:
			let hint = AXIsProcessTrusted() ? "读取中" : "需辅助功能"
			statusCard.set(dot: ClaudePalette.grey, title: "状态", value: text(hint, color: ClaudePalette.subText, font: sub))
		case .thinking:
			statusCard.set(dot: ClaudePalette.purple, title: "思考中", value: text(Self.elapsed(since: desktop.replyStartedAt, now: now)))
		case .replying:
			statusCard.set(dot: ClaudePalette.accent, title: "回复中", value: text(Self.elapsed(since: desktop.replyStartedAt, now: now)))
		case .idle:
			if let finished = desktop.lastReplyFinishedAt, now.timeIntervalSince(finished) < 60,
			   let duration = desktop.lastReplyDuration {
				statusCard.set(dot: ClaudePalette.green, title: "已完成", value: text(Self.format(duration), color: ClaudePalette.green))
			} else if let duration = desktop.lastReplyDuration {
				statusCard.set(dot: ClaudePalette.grey, title: "空闲", value: text("上次" + Self.format(duration), color: ClaudePalette.subText, font: sub))
			} else {
				statusCard.set(dot: ClaudePalette.grey, title: "空闲", value: text(""))
			}
		}
	}

	private func renderQuota(now: Date) {
		let title = desktop.modelName ?? bridge.latestModelName ?? "Claude"
		let primary = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
		let sub = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .regular)
		let value = NSMutableAttributedString()

		guard bridge.isBridgeInstalled else {
			value.append(NSAttributedString(string: "额度未接入", attributes: [.font: sub, .foregroundColor: ClaudePalette.subText]))
			quotaCard.set(dot: ClaudePalette.grey, title: title, value: value)
			quotaCard.setBars([])
			return
		}
		let windows: [(String, ClaudeRateWindow)] = [("5h", bridge.fiveHour), ("7d", bridge.sevenDay)].compactMap { pair in
			pair.1.map { (pair.0, $0) }
		}
		guard !windows.isEmpty else {
			value.append(NSAttributedString(string: "额度 —", attributes: [.font: sub, .foregroundColor: ClaudePalette.subText]))
			quotaCard.set(dot: ClaudePalette.grey, title: title, value: value)
			quotaCard.setBars([])
			return
		}
		for (index, (label, window)) in windows.enumerated() {
			if index > 0 {
				value.append(NSAttributedString(string: "·", attributes: [.font: sub, .foregroundColor: ClaudePalette.separator]))
			}
			let color: NSColor = window.usedFraction >= 0.80 ? ClaudePalette.red : (window.usedFraction >= 0.50 ? ClaudePalette.orange : .white)
			value.append(NSAttributedString(string: "\(label) ", attributes: [.font: sub, .foregroundColor: ClaudePalette.subText]))
			value.append(NSAttributedString(string: "\(Int(window.usedPercentage.rounded()))%", attributes: [.font: primary, .foregroundColor: color]))
			if let countdown = window.countdown(now: now) {
				value.append(NSAttributedString(string: " \(countdown)", attributes: [.font: sub, .foregroundColor: ClaudePalette.subText]))
			}
		}
		// Grey dot when the numbers are older than 2h (Claude Code hasn't run since).
		let isStale = bridge.rateLimitsUpdatedAt.map { now.timeIntervalSince($0) > 2 * 3600 } ?? true
		let worst = windows.map { $0.1.usedFraction }.max() ?? 0
		quotaCard.set(dot: isStale ? ClaudePalette.grey : ClaudePalette.usage(worst), title: title, value: value)
		quotaCard.setBars(windows.map { (CGFloat($0.1.usedFraction), ClaudePalette.usage($0.1.usedFraction)) })
	}

	private func renderCode() {
		let running = bridge.runningCount
		let waiting = bridge.waitingForPermissionCount
		let primary = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		let value = NSMutableAttributedString()
		value.append(NSAttributedString(string: "▶\(running)", attributes: [.font: primary, .foregroundColor: running > 0 ? ClaudePalette.blue : ClaudePalette.subText]))
		if waiting > 0 {
			value.append(NSAttributedString(string: " !\(waiting)", attributes: [.font: primary, .foregroundColor: ClaudePalette.orange]))
		}
		let dot: NSColor = waiting > 0 ? ClaudePalette.orange : (running > 0 ? ClaudePalette.blue : ClaudePalette.grey)
		codeCard.set(dot: dot, title: "Code", value: value)
		if waiting > 0 {
			codeCard.setBackground(NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.10, alpha: 1.0), border: ClaudePalette.orange.withAlphaComponent(0.8))
		} else {
			codeCard.setBackground(ClaudePalette.cardBackground)
		}
	}

	/// Context usage of the most recently active Claude Code session (Claude Desktop chats
	/// don't expose their context size anywhere Pock can read).
	private func renderContext() {
		guard let percent = bridge.latestContextPercentage else { return }
		let fraction = min(max(percent / 100.0, 0), 1)
		let barColor: NSColor
		let primary = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		if fraction >= 0.80 {
			contextCard.setBackground(NSColor(calibratedRed: 0.56, green: 0.10, blue: 0.10, alpha: 1.0),
									  border: NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.28, alpha: 0.90))
			barColor = NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.30, alpha: 1.0)
		} else if fraction >= 0.65 {
			contextCard.setBackground(NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.10, alpha: 1.0))
			barColor = NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.10, alpha: 1.0)
		} else {
			contextCard.setBackground(ClaudePalette.cardBackground)
			barColor = ClaudePalette.blue
		}
		let value = NSAttributedString(string: "\(Int(percent.rounded()))%", attributes: [.font: primary, .foregroundColor: NSColor.white])
		contextCard.set(dot: barColor, title: "Ctx", value: value)
		contextCard.setBars([(CGFloat(fraction), barColor)], track: NSColor(white: 1.0, alpha: fraction >= 0.80 ? 0.24 : 0.16))
	}

	// MARK: Quick actions

	private func visibleActions() -> [QuickAction] {
		switch desktop.phase {
		case .thinking, .replying:
			return [.stop]
		case .idle:
			var actions: [QuickAction] = [.newChat]
			if desktop.canRetry { actions.append(.retry) }
			if desktop.canCopy { actions.append(.copy) }
			if desktop.canPickModel { actions.append(.model) }
			if desktop.canDictate { actions.append(.voice) }
			return actions
		case .unavailable, .notRunning:
			// Without the accessibility tree only keyboard shortcuts work.
			return [.newChat, .stop]
		}
	}

	private func renderActions() {
		let actions = visibleActions()
		let key = actions.map { $0.rawValue }.joined(separator: ",")
		guard key != actionsKey else { return }
		actionsKey = key
		actionsStack.arrangedSubviews.forEach { view in
			actionsStack.removeArrangedSubview(view)
			view.removeFromSuperview()
		}
		for action in actions {
			actionsStack.addArrangedSubview(makeButton(for: action, alone: actions.count == 1))
		}
	}

	private func makeButton(for action: QuickAction, alone: Bool) -> NSButton {
		let title: String
		let symbol: String
		switch action {
		case .newChat: title = "新对话"; symbol = "square.and.pencil"
		case .stop: title = "停止"; symbol = "stop.fill"
		case .retry: title = "重答"; symbol = "arrow.clockwise"
		case .copy: title = "复制"; symbol = "doc.on.doc"
		case .model: title = "模型"; symbol = "cpu"
		case .voice: title = "语音"; symbol = "mic.fill"
		}
		let button: NSButton
		let wide = action == .stop && alone
		if #available(macOS 11.0, *), let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
			if wide {
				button = NSButton(title: title, image: image, target: self, action: #selector(didTapAction(_:)))
				button.imagePosition = .imageLeading
			} else {
				button = NSButton(image: image, target: self, action: #selector(didTapAction(_:)))
			}
		} else {
			button = NSButton(title: title, target: self, action: #selector(didTapAction(_:)))
		}
		button.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
		button.bezelColor = action == .stop
			? NSColor(calibratedRed: 0.75, green: 0.18, blue: 0.16, alpha: 1.0)
			: (action == .newChat ? ClaudePalette.accent : NSColor(white: 0.24, alpha: 1.0))
		button.translatesAutoresizingMaskIntoConstraints = false
		button.heightAnchor.constraint(equalToConstant: 30).isActive = true
		button.widthAnchor.constraint(equalToConstant: wide ? Width.stopButton : Width.iconButton).isActive = true
		return button
	}

	@objc private func didTapAction(_ sender: NSButton) {
		guard let raw = sender.identifier?.rawValue, let action = QuickAction(rawValue: raw) else { return }
		let service = ClaudeDesktopStatusService.shared
		switch action {
		case .newChat:
			KeyStroke.send(keyCode: 0x2D, flags: .maskCommand) // ⌘N
		case .stop:
			if !service.perform(.stop) {
				KeyStroke.send(keyCode: 0x35, flags: []) // Esc
			}
		case .retry:
			service.perform(.retry)
		case .copy:
			service.perform(.copyLastReply)
		case .model:
			service.perform(.pickModel)
		case .voice:
			service.perform(.dictate)
		}
	}

	// MARK: Claude Code sessions

	/// Brings the app that runs a Claude Code session to the front: sessions waiting for a
	/// permission first, then running ones. Repeated taps cycle through them.
	/// macOS gives no way to focus a specific terminal tab, so this activates the host app.
	private func jumpToClaudeCodeSession() {
		let ordered = bridge.sessions.filter { $0.state == .waitingForPermission }
			+ bridge.sessions.filter { $0.state == .running }
		let candidates = ordered.isEmpty ? Array(bridge.sessions.prefix(1)) : ordered
		guard !candidates.isEmpty else { return }
		var target = candidates[0]
		if let last = lastJumpedSessionId, let index = candidates.firstIndex(where: { $0.id == last }) {
			target = candidates[(index + 1) % candidates.count]
		}
		lastJumpedSessionId = target.id
		guard let host = target.hostBundleIdentifier,
			  let app = NSRunningApplication.runningApplications(withBundleIdentifier: host).first else {
			Roger.debug("[ClaudeDesktopTouchBarController] No running host app for session \(target.id).")
			return
		}
		app.activate(options: [.activateIgnoringOtherApps])
	}

	// MARK: Formatting

	private static func elapsed(since start: Date?, now: Date) -> String {
		guard let start = start else { return "" }
		return format(now.timeIntervalSince(start))
	}

	/// 8.4s, 42s, 3m05s
	private static func format(_ interval: TimeInterval) -> String {
		let seconds = max(0, interval)
		if seconds < 10 { return String(format: "%.1fs", seconds) }
		if seconds < 60 { return "\(Int(seconds))s" }
		let total = Int(seconds)
		return "\(total / 60)m\(String(format: "%02d", total % 60))s"
	}
}
