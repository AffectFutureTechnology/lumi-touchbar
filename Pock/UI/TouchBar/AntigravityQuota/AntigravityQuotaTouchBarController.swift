//
//  AntigravityQuotaTouchBarController.swift
//  Pock
//

import Cocoa
import ApplicationServices
import PockKit

private extension NSTouchBarItem.Identifier {
	static let agEscape = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.escape")
	static let agQuotaPanel = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.quotaPanel")
	static let agBackToDock = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.backToDock")
}

/// Custom rounded progress bar for Touch Bar quota cards.
private final class QuotaProgressBarView: NSView {

	var progress: CGFloat = 0 {
		didSet { needsDisplay = true }
	}
	var fillColor: NSColor = .systemGreen {
		didSet { needsDisplay = true }
	}
	var trackColor: NSColor = NSColor(white: 1.0, alpha: 0.16) {
		didSet { needsDisplay = true }
	}

	override var isFlipped: Bool { true }

	override func draw(_ dirtyRect: NSRect) {
		let radius = bounds.height / 2.0
		let trackPath = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
		trackColor.setFill()
		trackPath.fill()

		let clamped = min(max(progress, 0), 1)
		guard clamped > 0.005 else { return }
		let fillWidth = max(bounds.height, bounds.width * clamped)
		let fillRect = NSRect(x: 0, y: 0, width: min(fillWidth, bounds.width), height: bounds.height)
		let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius)
		fillColor.setFill()
		fillPath.fill()
	}
}

/// Single quota pool card (e.g. Gemini or Claude/GPT) showing 5h & 7d bars, percentages, and countdown.
private final class QuotaPoolCardView: NSView {

	private let dotView = NSView()
	private let titleLabel = NSTextField(labelWithString: "")
	private let summaryLabel = NSTextField(labelWithString: "")
	private let bar5h = QuotaProgressBarView()
	private let bar7d = QuotaProgressBarView()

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
		layer?.backgroundColor = NSColor(white: 0.21, alpha: 1.0).cgColor

		dotView.wantsLayer = true
		dotView.layer?.cornerRadius = 3
		dotView.translatesAutoresizingMaskIntoConstraints = false

		titleLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
		titleLabel.textColor = .white
		titleLabel.lineBreakMode = .byTruncatingTail
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		summaryLabel.font = .monospacedDigitSystemFont(ofSize: 10.0, weight: .medium)
		summaryLabel.textColor = NSColor(white: 0.88, alpha: 1.0)
		summaryLabel.alignment = .right
		summaryLabel.lineBreakMode = .byTruncatingTail
		summaryLabel.translatesAutoresizingMaskIntoConstraints = false

		bar5h.translatesAutoresizingMaskIntoConstraints = false
		bar7d.translatesAutoresizingMaskIntoConstraints = false

		addSubview(dotView)
		addSubview(titleLabel)
		addSubview(summaryLabel)
		addSubview(bar5h)
		addSubview(bar7d)

		titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
		summaryLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 30),

			dotView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
			dotView.topAnchor.constraint(equalTo: topAnchor, constant: 7),
			dotView.widthAnchor.constraint(equalToConstant: 6),
			dotView.heightAnchor.constraint(equalToConstant: 6),

			titleLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 5),
			titleLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			summaryLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 6),
			summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
			summaryLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			bar5h.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
			bar5h.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			bar5h.heightAnchor.constraint(equalToConstant: 4),

			bar7d.leadingAnchor.constraint(equalTo: bar5h.trailingAnchor, constant: 5),
			bar7d.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
			bar7d.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			bar7d.heightAnchor.constraint(equalToConstant: 4),
			bar7d.widthAnchor.constraint(equalTo: bar5h.widthAnchor)
		])

		let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
		addGestureRecognizer(click)
	}

	@objc private func handleTap() {
		onTap?()
	}

	func configure(with pool: AntigravityQuotaPool, showCountdown: Bool, showExactResetTime: Bool, isStale: Bool) {
		titleLabel.stringValue = pool.shortTitle

		let b5 = pool.fiveHourBucket
		let b7 = pool.weeklyBucket ?? pool.buckets.first

		// Pick worst status for the indicator dot
		let activeBuckets = [b5, b7].compactMap { $0 }
		let worstColor = Self.worstColor(for: activeBuckets, isStale: isStale)
		dotView.layer?.backgroundColor = worstColor.cgColor

		// Configure progress bars
		if let b5 = b5 {
			bar5h.progress = CGFloat(b5.remainingFraction)
			bar5h.fillColor = Self.color(for: b5)
			bar5h.isHidden = false
		} else {
			bar5h.progress = 0
			bar5h.isHidden = true
		}

		if let b7 = b7 {
			bar7d.progress = CGFloat(b7.remainingFraction)
			bar7d.fillColor = Self.color(for: b7)
			bar7d.isHidden = false
		} else {
			bar7d.progress = 0
			bar7d.isHidden = true
		}

		// Build compact attributed summary text
		let text = NSMutableAttributedString()
		let primaryFont = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)
		let subFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
		let subColor = NSColor(white: 0.65, alpha: 1.0)
		let sepColor = NSColor(white: 0.45, alpha: 1.0)

		func appendBucket(_ bucket: AntigravityQuotaBucket, prefix: String) {
			if text.length > 0 {
				text.append(NSAttributedString(string: " · ", attributes: [.font: subFont, .foregroundColor: sepColor]))
			}
			let labelColor = Self.textColor(for: bucket)
			if showExactResetTime {
				let resetDisplay: String
				if let rawReset = bucket.resetTimeText {
					if prefix == "5h", let timePart = rawReset.split(separator: " ").last {
						resetDisplay = String(timePart)
					} else {
						resetDisplay = rawReset
					}
				} else {
					resetDisplay = bucket.percentText
				}
				text.append(NSAttributedString(string: "\(prefix) ", attributes: [.font: subFont, .foregroundColor: subColor]))
				text.append(NSAttributedString(string: resetDisplay, attributes: [.font: primaryFont, .foregroundColor: labelColor]))
			} else {
				text.append(NSAttributedString(string: "\(prefix) ", attributes: [.font: subFont, .foregroundColor: subColor]))
				text.append(NSAttributedString(string: bucket.percentText, attributes: [.font: primaryFont, .foregroundColor: labelColor]))
				if showCountdown, let cd = bucket.liveCountdownShort {
					text.append(NSAttributedString(string: " \(cd)", attributes: [.font: subFont, .foregroundColor: subColor]))
				}
			}
		}

		if let b5 = b5 {
			appendBucket(b5, prefix: "5h")
		}
		if let b7 = b7, b7.bucketId != b5?.bucketId {
			appendBucket(b7, prefix: "7d")
		}

		summaryLabel.attributedStringValue = text
	}

	private static func color(for bucket: AntigravityQuotaBucket) -> NSColor {
		if bucket.isExhausted || bucket.remainingFraction < 0.20 || bucket.paceTierKey == "critical" {
			return NSColor(calibratedRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0) // Coral red
		}
		if bucket.remainingFraction < 0.50 || bucket.paceTierKey == "overburn" {
			return NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.04, alpha: 1.0) // Amber orange
		}
		return NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0) // Emerald green
	}

	private static func textColor(for bucket: AntigravityQuotaBucket) -> NSColor {
		if bucket.isExhausted || bucket.remainingFraction < 0.20 || bucket.paceTierKey == "critical" {
			return NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.38, alpha: 1.0)
		}
		if bucket.remainingFraction < 0.50 || bucket.paceTierKey == "overburn" {
			return NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.28, alpha: 1.0)
		}
		return .white
	}

	private static func worstColor(for buckets: [AntigravityQuotaBucket], isStale: Bool) -> NSColor {
		if isStale {
			return NSColor(white: 0.55, alpha: 1.0)
		}
		if buckets.contains(where: { $0.isExhausted || $0.remainingFraction < 0.20 || $0.paceTierKey == "critical" }) {
			return NSColor(calibratedRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
		}
		if buckets.contains(where: { $0.remainingFraction < 0.50 || $0.paceTierKey == "overburn" }) {
			return NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)
		}
		return NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0)
	}
}

/// Touch Bar controller displayed automatically when Antigravity is the active application.
internal final class AntigravityQuotaTouchBarController: PKTouchBarController {

	private let service = AntigravityQuotaService()
	private var latestSnapshot: AntigravityQuotaSnapshot?
	private var showExactResetTime: Bool = false

	// UI refs
	private var escapeContainerView: NSView?
	private var escapeButton: NSButton?
	private var escapeWidthConstraint: NSLayoutConstraint?
	private var cardsStackView: NSStackView?
	private var emptyStatusButton: NSButton?

	/// Callback invoked when the user taps "Dock" to temporarily return to Pock's main bar.
	var onRequestBackToDock: (() -> Void)?

	override func didLoad() {
		super.didLoad()
		service.onUpdate = { [weak self] snapshot in
			self?.latestSnapshot = snapshot
			self?.renderSnapshot()
		}
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(settingsDidChange),
			name: .didChangeEscapeKeySettings,
			object: nil
		)
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(settingsDidChange),
			name: .didChangeAntigravityQuotaSettings,
			object: nil
		)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
		service.stop()
	}

	override func present() {
		guard AppController.shared.isLocked == false, isVisible == false else {
			return
		}
		let placement: Int64
		switch Preferences[.layoutStyle] as LayoutStyle {
		case .withControlStrip:
			placement = 0
		case .fullWidth:
			placement = 1
		}
		isVisible = true
		if #available(macOS 10.14, *) {
			NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		} else {
			NSTouchBar.presentSystemModalFunctionBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		}
		service.start()
	}

	override func minimize() {
		service.stop()
		super.minimize()
	}

	override func dismiss() {
		service.stop()
		super.dismiss()
	}

	override func makeTouchBar() -> NSTouchBar? {
		let bar = NSTouchBar()
		bar.delegate = self
		bar.defaultItemIdentifiers = [.agEscape, .agQuotaPanel, .flexibleSpace, .agBackToDock]
		return bar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		switch identifier {
		case .agEscape:
			let item = NSCustomTouchBarItem(identifier: .agEscape)
			let container = NSView(frame: .zero)
			container.translatesAutoresizingMaskIntoConstraints = false
			let widthConstraint = container.widthAnchor.constraint(equalToConstant: CGFloat(Preferences[.escapeKeyWidth] as Double))
			widthConstraint.isActive = true
			container.heightAnchor.constraint(equalToConstant: 30).isActive = true

			let button = NSButton(title: "esc", target: self, action: #selector(didTapEscapeKey))
			button.translatesAutoresizingMaskIntoConstraints = false

			self.escapeContainerView = container
			self.escapeButton = button
			self.escapeWidthConstraint = widthConstraint
			item.view = container
			updateEscapeKeyAppearance()
			return item

		case .agQuotaPanel:
			let item = NSCustomTouchBarItem(identifier: .agQuotaPanel)
			let stack = NSStackView(frame: .zero)
			stack.orientation = .horizontal
			stack.alignment = .centerY
			stack.distribution = .fillEqually
			stack.spacing = 6
			stack.translatesAutoresizingMaskIntoConstraints = false
			stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
			self.cardsStackView = stack
			item.view = stack
			renderSnapshot()
			return item

		case .agBackToDock:
			let item = NSCustomTouchBarItem(identifier: .agBackToDock)
			let button = NSButton(title: "Dock", target: self, action: #selector(didTapBackToDock))
			button.bezelColor = NSColor(white: 0.26, alpha: 1.0)
			button.widthAnchor.constraint(equalToConstant: 52).isActive = true
			item.view = button
			return item

		default:
			return nil
		}
	}

	// MARK: Rendering
	private func renderSnapshot() {
		guard let stack = cardsStackView else { return }
		stack.arrangedSubviews.forEach { view in
			stack.removeArrangedSubview(view)
			view.removeFromSuperview()
		}

		guard let snapshot = latestSnapshot, !snapshot.pools.isEmpty else {
			let btn = NSButton(
				title: "antigravity.quota.no-data".localized,
				target: self,
				action: #selector(didTapRefresh)
			)
			btn.bezelColor = NSColor(white: 0.22, alpha: 1.0)
			self.emptyStatusButton = btn
			stack.addArrangedSubview(btn)
			return
		}

		let showCountdown: Bool = Preferences[.antigravityQuotaShowCountdown]
		let poolsToShow = Array(snapshot.pools.prefix(2))
		let cardWidth: CGFloat = poolsToShow.count == 1 ? 340 : 246

		for pool in poolsToShow {
			let card = QuotaPoolCardView(frame: .zero)
			card.translatesAutoresizingMaskIntoConstraints = false
			card.widthAnchor.constraint(equalToConstant: cardWidth).isActive = true
			card.configure(
				with: pool,
				showCountdown: showCountdown,
				showExactResetTime: showExactResetTime,
				isStale: snapshot.isStale
			)
			card.onTap = { [weak self] in
				self?.didTapCard()
			}
			stack.addArrangedSubview(card)
		}
	}

	private func updateEscapeKeyAppearance() {
		guard let container = escapeContainerView,
			  let button = escapeButton,
			  let widthConstraint = escapeWidthConstraint else {
			return
		}
		let shouldShow = Preferences.shouldShowEscapeKey(for: AntigravityQuotaService.antigravityBundleIdentifier)
		let width = CGFloat(Preferences[.escapeKeyWidth] as Double)
		if shouldShow {
			if button.superview !== container {
				container.addSubview(button)
				NSLayoutConstraint.activate([
					button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
					button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
					button.topAnchor.constraint(equalTo: container.topAnchor),
					button.bottomAnchor.constraint(equalTo: container.bottomAnchor)
				])
			}
			button.isHidden = false
			widthConstraint.constant = width
		} else {
			button.removeFromSuperview()
			widthConstraint.constant = 0
		}
		container.needsLayout = true
		container.superview?.needsLayout = true
	}

	// MARK: Actions
	@objc private func settingsDidChange() {
		updateEscapeKeyAppearance()
		renderSnapshot()
	}

	private func didTapCard() {
		showExactResetTime.toggle()
		renderSnapshot()
		service.reloadNow()
	}

	@objc private func didTapRefresh() {
		service.reloadNow()
	}

	@objc private func didTapBackToDock() {
		onRequestBackToDock?()
	}

	@objc private func didTapEscapeKey() {
		let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
		guard AXIsProcessTrustedWithOptions(options) else {
			Roger.debug("[AntigravityQuotaTouchBarController] Accessibility permission required to send Escape key.")
			return
		}
		let source = CGEventSource(stateID: .hidSystemState)
		CGEvent(keyboardEventSource: source, virtualKey: 0x35, keyDown: true)?.post(tap: .cghidEventTap)
		CGEvent(keyboardEventSource: source, virtualKey: 0x35, keyDown: false)?.post(tap: .cghidEventTap)
	}
}
