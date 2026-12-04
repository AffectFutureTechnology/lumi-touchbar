//
//  AntigravityQuotaTouchBarController.swift
//  Pock
//

import Cocoa
import ApplicationServices
import PockKit

private extension NSTouchBarItem.Identifier {
	static let agEscape = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.escape")
	static let agBackToDock = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.backToDock")
	static let agQuotaPanel = NSTouchBarItem.Identifier("com.pigigaldi.pock.ag.quotaPanel")
}

/// Custom rounded progress bar for Touch Bar cards.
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

/// Card 1: Current session context usage. Turns the entire card red when usage >= 80%.
private final class ContextUsageCardView: NSView {

	private let dotView = NSView()
	private let titleLabel = NSTextField(labelWithString: "Ctx")
	private let valueLabel = NSTextField(labelWithString: "")
	private let barView = QuotaProgressBarView()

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

		titleLabel.font = .systemFont(ofSize: 10.0, weight: .semibold)
		titleLabel.textColor = .white
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		valueLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		valueLabel.textColor = .white
		valueLabel.alignment = .right
		valueLabel.lineBreakMode = .byTruncatingTail
		valueLabel.translatesAutoresizingMaskIntoConstraints = false

		barView.translatesAutoresizingMaskIntoConstraints = false

		addSubview(dotView)
		addSubview(titleLabel)
		addSubview(valueLabel)
		addSubview(barView)

		titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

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

			barView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			barView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
			barView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			barView.heightAnchor.constraint(equalToConstant: 4)
		])

		let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
		addGestureRecognizer(click)
	}

	@objc private func handleTap() {
		onTap?()
	}

	func configure(with usage: AntigravityContextUsage, compact: Bool) {
		let fraction = usage.usageFraction
		let barColor: NSColor
		if fraction >= 0.80 {
			// High context alert: turn the entire card red!
			layer?.backgroundColor = NSColor(calibratedRed: 0.56, green: 0.10, blue: 0.10, alpha: 1.0).cgColor
			layer?.borderWidth = 1.0
			layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.28, alpha: 0.90).cgColor
			barColor = NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.30, alpha: 1.0)
			barView.trackColor = NSColor(white: 1.0, alpha: 0.24)
		} else if fraction >= 0.65 {
			layer?.backgroundColor = NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.10, alpha: 1.0).cgColor
			layer?.borderWidth = 0
			barColor = NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.10, alpha: 1.0)
			barView.trackColor = NSColor(white: 1.0, alpha: 0.18)
		} else {
			layer?.backgroundColor = NSColor(white: 0.21, alpha: 1.0).cgColor
			layer?.borderWidth = 0
			barColor = NSColor(calibratedRed: 0.39, green: 0.65, blue: 1.0, alpha: 1.0)
			barView.trackColor = NSColor(white: 1.0, alpha: 0.16)
		}

		dotView.layer?.backgroundColor = barColor.cgColor
		barView.progress = CGFloat(fraction)
		barView.fillColor = barColor

		let primaryFont = NSFont.monospacedDigitSystemFont(ofSize: compact ? 9.0 : 9.5, weight: .semibold)
		let subFont = NSFont.monospacedDigitSystemFont(ofSize: compact ? 8.5 : 9.0, weight: .regular)
		let subColor = fraction >= 0.80 ? NSColor(white: 0.92, alpha: 0.85) : NSColor(white: 0.68, alpha: 1.0)

		let text = NSMutableAttributedString()
		text.append(NSAttributedString(string: usage.formattedUsed, attributes: [.font: primaryFont, .foregroundColor: NSColor.white]))
		if !compact {
			text.append(NSAttributedString(string: "/\(usage.formattedMax)", attributes: [.font: subFont, .foregroundColor: subColor]))
		}
		text.append(NSAttributedString(string: " \(usage.percentInt)%", attributes: [.font: primaryFont, .foregroundColor: fraction >= 0.80 ? NSColor(calibratedRed: 1.0, green: 0.85, blue: 0.82, alpha: 1.0) : NSColor.white]))
		valueLabel.attributedStringValue = text
	}
}

/// Card 2: Model + live output speed (top row) and Today's tokens + estimated cost (bottom row).
private final class TodayStatsCardView: NSView {

	private let topLeftLabel = NSTextField(labelWithString: "")
	private let topRightLabel = NSTextField(labelWithString: "")
	private let bottomLabel = NSTextField(labelWithString: "")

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

		topLeftLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
		topLeftLabel.textColor = .white
		topLeftLabel.lineBreakMode = .byTruncatingTail
		topLeftLabel.translatesAutoresizingMaskIntoConstraints = false

		topRightLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
		topRightLabel.textColor = NSColor(calibratedRed: 0.39, green: 0.84, blue: 1.0, alpha: 1.0)
		topRightLabel.alignment = .right
		topRightLabel.translatesAutoresizingMaskIntoConstraints = false

		bottomLabel.font = .monospacedDigitSystemFont(ofSize: 9.0, weight: .regular)
		bottomLabel.textColor = NSColor(white: 0.72, alpha: 1.0)
		bottomLabel.lineBreakMode = .byTruncatingTail
		bottomLabel.translatesAutoresizingMaskIntoConstraints = false

		addSubview(topLeftLabel)
		addSubview(topRightLabel)
		addSubview(bottomLabel)

		topRightLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

		NSLayoutConstraint.activate([
			heightAnchor.constraint(equalToConstant: 30),

			topLeftLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
			topLeftLabel.topAnchor.constraint(equalTo: topAnchor, constant: 3),

			topRightLabel.leadingAnchor.constraint(greaterThanOrEqualTo: topLeftLabel.trailingAnchor, constant: 4),
			topRightLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
			topRightLabel.centerYAnchor.constraint(equalTo: topLeftLabel.centerYAnchor),

			bottomLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
			bottomLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
			bottomLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
		])

		let click = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
		addGestureRecognizer(click)
	}

	@objc private func handleTap() {
		onTap?()
	}

	func configure(usage: AntigravityContextUsage?, today: AntigravityTodaySummary?) {
		if let usage = usage {
			topLeftLabel.stringValue = usage.modelShortName
			if let tps = usage.streamingTps, tps > 0 {
				topRightLabel.stringValue = "\(Int(round(tps)))t/s"
			} else {
				topRightLabel.stringValue = ""
			}
		} else {
			topLeftLabel.stringValue = "Antigravity"
			topRightLabel.stringValue = ""
		}

		if let today = today {
			let text = NSMutableAttributedString()
			let labelFont = NSFont.systemFont(ofSize: 8.8, weight: .regular)
			let numFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .medium)
			let dim = NSColor(white: 0.62, alpha: 1.0)
			let bright = NSColor(white: 0.90, alpha: 1.0)
			let gold = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.35, alpha: 1.0)

			text.append(NSAttributedString(string: "今日 ", attributes: [.font: labelFont, .foregroundColor: dim]))
			text.append(NSAttributedString(string: today.formattedTokens, attributes: [.font: numFont, .foregroundColor: bright]))
			text.append(NSAttributedString(string: " · ", attributes: [.font: labelFont, .foregroundColor: dim]))
			text.append(NSAttributedString(string: today.formattedCost, attributes: [.font: numFont, .foregroundColor: gold]))
			bottomLabel.attributedStringValue = text
		} else {
			bottomLabel.stringValue = "今日 0"
		}
	}
}

/// Card 3 & 4: Quota pool card (Gemini / Claude&GPT) showing 5h & 7d bars, percentages, and countdown.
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

		titleLabel.font = .systemFont(ofSize: 10.0, weight: .semibold)
		titleLabel.textColor = .white
		titleLabel.lineBreakMode = .byTruncatingTail
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		summaryLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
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

			dotView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			dotView.topAnchor.constraint(equalTo: topAnchor, constant: 7),
			dotView.widthAnchor.constraint(equalToConstant: 6),
			dotView.heightAnchor.constraint(equalToConstant: 6),

			titleLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 4),
			titleLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			summaryLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 3),
			summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
			summaryLabel.centerYAnchor.constraint(equalTo: dotView.centerYAnchor),

			bar5h.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
			bar5h.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
			bar5h.heightAnchor.constraint(equalToConstant: 4),

			bar7d.leadingAnchor.constraint(equalTo: bar5h.trailingAnchor, constant: 4),
			bar7d.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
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

	func configure(with pool: AntigravityQuotaPool, showCountdown: Bool, showExactResetTime: Bool, isStale: Bool, compact: Bool) {
		if compact {
			titleLabel.stringValue = pool.shortTitle == "Claude/GPT" ? "C/G" : (pool.shortTitle == "Gemini" ? "Gem" : pool.shortTitle)
		} else {
			titleLabel.stringValue = pool.shortTitle
		}

		let b5 = pool.fiveHourBucket
		let b7 = pool.weeklyBucket ?? pool.buckets.first

		let activeBuckets = [b5, b7].compactMap { $0 }
		let worstColor = Self.worstColor(for: activeBuckets, isStale: isStale)
		dotView.layer?.backgroundColor = worstColor.cgColor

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

		let text = NSMutableAttributedString()
		let primaryFont = NSFont.monospacedDigitSystemFont(ofSize: compact ? 9.0 : 9.5, weight: .semibold)
		let subFont = NSFont.monospacedDigitSystemFont(ofSize: compact ? 8.5 : 9.0, weight: .regular)
		let subColor = NSColor(white: 0.65, alpha: 1.0)
		let sepColor = NSColor(white: 0.45, alpha: 1.0)

		func appendBucket(_ bucket: AntigravityQuotaBucket, prefix: String) {
			if text.length > 0 {
				text.append(NSAttributedString(string: "·", attributes: [.font: subFont, .foregroundColor: sepColor]))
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
				text.append(NSAttributedString(string: "\(prefix)", attributes: [.font: subFont, .foregroundColor: subColor]))
				text.append(NSAttributedString(string: " \(resetDisplay)", attributes: [.font: primaryFont, .foregroundColor: labelColor]))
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
			return NSColor(calibratedRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
		}
		if bucket.remainingFraction < 0.50 || bucket.paceTierKey == "overburn" {
			return NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)
		}
		return NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0)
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

/// Touch Bar controller displayed automatically when Antigravity / Antigravity IDE is active.
/// Flat edge-to-edge layout: [optional ESC] [Dock] [Ctx] [Model/Speed & Today] [Gemini] [Claude/GPT]
internal final class AntigravityQuotaTouchBarController: PKTouchBarController {

	private let service = AntigravityQuotaService()
	private var latestSnapshot: AntigravityQuotaSnapshot?
	private var showExactResetTime: Bool = false

	// UI refs
	private var escapeContainerView: NSView?
	private var escapeButton: NSButton?
	private var escapeWidthConstraint: NSLayoutConstraint?
	private var cardsStackView: NSStackView?

	/// Bundle ID of the active Antigravity app (desktop or IDE) for ESC rule lookup.
	var activeBundleIdentifier: String = "com.google.antigravity"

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
		isVisible = true
		presentModalBar()
		service.start(enableTickTimer: true)
	}

	/// Re-asserts this Touch Bar on top if macOS displaced it (e.g. after app update/restart or system modal sheet).
	func reassertOnTop() {
		guard AppController.shared.isLocked == false,
			  AppController.shared.isHiddenByUser == false,
			  isVisible else {
			return
		}
		presentModalBar()
	}

	private func presentModalBar() {
		let placement: Int64
		switch Preferences[.layoutStyle] as LayoutStyle {
		case .withControlStrip:
			placement = 0
		case .fullWidth:
			placement = 1
		}
		if #available(macOS 10.14, *) {
			NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		} else {
			NSTouchBar.presentSystemModalFunctionBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		}
		async(after: 0.08) {
			TouchBarHelper.hideCloseButtonIfNeeded()
		}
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
		bar.defaultItemIdentifiers = [.agEscape, .agBackToDock, .agQuotaPanel]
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

		case .agBackToDock:
			let item = NSCustomTouchBarItem(identifier: .agBackToDock)
			let button = NSButton(title: "Dock", target: self, action: #selector(didTapBackToDock))
			button.bezelColor = NSColor(white: 0.26, alpha: 1.0)
			button.widthAnchor.constraint(equalToConstant: 52).isActive = true
			item.view = button
			return item

		case .agQuotaPanel:
			let item = NSCustomTouchBarItem(identifier: .agQuotaPanel)
			let stack = NSStackView(frame: .zero)
			stack.orientation = .horizontal
			stack.alignment = .centerY
			stack.distribution = .fill
			stack.spacing = 5
			stack.translatesAutoresizingMaskIntoConstraints = false
			stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
			self.cardsStackView = stack
			item.view = stack
			renderSnapshot()
			return item

		default:
			return nil
		}
	}

	// MARK: Rendering (Flat 4-card edge-to-edge layout)
	private func renderSnapshot() {
		guard let stack = cardsStackView else { return }
		stack.arrangedSubviews.forEach { view in
			stack.removeArrangedSubview(view)
			view.removeFromSuperview()
		}

		guard let snapshot = latestSnapshot else {
			let btn = NSButton(
				title: "antigravity.quota.no-data".localized,
				target: self,
				action: #selector(didTapRefresh)
			)
			btn.bezelColor = NSColor(white: 0.22, alpha: 1.0)
			stack.addArrangedSubview(btn)
			return
		}

		let showCountdown: Bool = Preferences[.antigravityQuotaShowCountdown]
		let isFullWidth = (Preferences[.layoutStyle] as LayoutStyle) == .fullWidth
		let escVisible = Preferences.shouldShowEscapeKey(for: activeBundleIdentifier)
		let escWidth: CGFloat = escVisible ? CGFloat(Preferences[.escapeKeyWidth] as Double) : 0

		let poolsToShow = Array(snapshot.pools.prefix(2))
		let hasContext = snapshot.contextUsage != nil
		let hasTodayOrSpeed = (snapshot.contextUsage != nil || snapshot.todaySummary != nil)

		let totalBudget: CGFloat = isFullWidth ? 1000 : 716
		let leftReserved: CGFloat = 52 + (escVisible ? escWidth + 8 : 0) + 10
		let available = max(340, totalBudget - leftReserved)
		let cardCount = (hasContext ? 1 : 0) + (hasTodayOrSpeed ? 1 : 0) + poolsToShow.count
		let totalSpacing = CGFloat(max(0, cardCount - 1)) * 5.0
		let usable = available - totalSpacing

		// Proportional flat widths that fill 100% of available Touch Bar space cleanly
		var ctxWidth: CGFloat = 0
		var statsWidth: CGFloat = 0
		var poolWidth: CGFloat = 0

		if hasContext && hasTodayOrSpeed && poolsToShow.count == 2 {
			ctxWidth = floor(usable * 0.175)     // ~106pt on 685pt bar
			statsWidth = floor(usable * 0.205)   // ~124pt on 685pt bar
			poolWidth = floor((usable - ctxWidth - statsWidth) / 2.0) // ~188pt each
		} else if hasContext && hasTodayOrSpeed && poolsToShow.count == 1 {
			ctxWidth = floor(usable * 0.25)
			statsWidth = floor(usable * 0.30)
			poolWidth = usable - ctxWidth - statsWidth
		} else if hasContext && hasTodayOrSpeed {
			ctxWidth = floor(usable * 0.45)
			statsWidth = usable - ctxWidth
		} else if !poolsToShow.isEmpty {
			poolWidth = floor(usable / CGFloat(poolsToShow.count))
		}

		let compactCtx = ctxWidth < 130
		let compactPool = poolWidth < 212

		if let usage = snapshot.contextUsage, ctxWidth > 0 {
			let ctxCard = ContextUsageCardView(frame: .zero)
			ctxCard.translatesAutoresizingMaskIntoConstraints = false
			ctxCard.widthAnchor.constraint(equalToConstant: ctxWidth).isActive = true
			ctxCard.configure(with: usage, compact: compactCtx)
			ctxCard.onTap = { [weak self] in
				self?.didTapRefresh()
			}
			stack.addArrangedSubview(ctxCard)
		}

		if hasTodayOrSpeed, statsWidth > 0 {
			let statsCard = TodayStatsCardView(frame: .zero)
			statsCard.translatesAutoresizingMaskIntoConstraints = false
			statsCard.widthAnchor.constraint(equalToConstant: statsWidth).isActive = true
			statsCard.configure(usage: snapshot.contextUsage, today: snapshot.todaySummary)
			statsCard.onTap = { [weak self] in
				self?.didTapRefresh()
			}
			stack.addArrangedSubview(statsCard)
		}

		for pool in poolsToShow {
			let card = QuotaPoolCardView(frame: .zero)
			card.translatesAutoresizingMaskIntoConstraints = false
			card.widthAnchor.constraint(equalToConstant: poolWidth).isActive = true
			card.configure(
				with: pool,
				showCountdown: showCountdown,
				showExactResetTime: showExactResetTime,
				isStale: snapshot.isStale,
				compact: compactPool
			)
			card.onTap = { [weak self] in
				self?.didTapQuotaCard()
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
		let shouldShow = Preferences.shouldShowEscapeKey(for: activeBundleIdentifier)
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

	private func didTapQuotaCard() {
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
