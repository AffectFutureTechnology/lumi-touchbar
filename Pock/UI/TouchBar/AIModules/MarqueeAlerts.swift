//
//  MarqueeAlerts.swift
//  Pock
//
//  Per-app colors for the completion marquee, and the WeChat new-message alert.
//
//    Claude Desktop reply finished  -> Claude orange
//    Antigravity session finished   -> Google blue / red / yellow / green
//    WeChat unread badge went up    -> WeChat green
//
//  Each source can instead use the rainbow or one custom color (Widgets manager > marquee module).
//  The WeChat alert only reads the number on WeChat's Dock icon; it never reads messages.
//

import Cocoa

private func rgb(_ hex: UInt32) -> NSColor {
	return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
				   green: CGFloat((hex >> 8) & 0xFF) / 255,
				   blue: CGFloat(hex & 0xFF) / 255,
				   alpha: 1)
}

internal extension MarqueePalette {
	static let claude = MarqueePalette(colors: [rgb(0xD97757), rgb(0xF2B08F), rgb(0xC15F3C), rgb(0xE8956F)], banded: false)
	static let google = MarqueePalette(colors: [rgb(0x4285F4), rgb(0xEA4335), rgb(0xFBBC05), rgb(0x34A853)], banded: true)
	static let wechat = MarqueePalette(colors: [rgb(0x07C160), rgb(0x2DD47E), rgb(0x05A050), rgb(0x7BE3A4)], banded: false)

	/// One color, flowing between a lighter and a darker shade of itself.
	static func single(_ color: NSColor) -> MarqueePalette {
		let base = color.usingColorSpace(.sRGB) ?? color
		let light = base.blended(withFraction: 0.45, of: .white) ?? base
		let dark = base.blended(withFraction: 0.3, of: .black) ?? base
		return MarqueePalette(colors: [base, light, base, dark], banded: false)
	}
}

internal enum MarqueeAlertSource: String, CaseIterable {
	case claude, antigravity, wechat

	var titleKey: String { return "ai-module.completion-marquee.source.\(rawValue)" }
	var brandPalette: MarqueePalette {
		switch self {
		case .claude: return .claude
		case .antigravity: return .google
		case .wechat: return .wechat
		}
	}
	var defaultCustomColor: NSColor { return brandPalette.colors[0] }
}

internal enum MarqueeStyle: String, CaseIterable {
	case brand, rainbow, custom
	var titleKey: String { return "ai-module.completion-marquee.style.\(rawValue)" }
}

internal enum MarqueeAlerts {

	private static var module: CompletionMarqueeAIModule { return AIModuleRegistry.shared.completionMarquee }

	static func style(for source: MarqueeAlertSource) -> MarqueeStyle {
		let raw = UserDefaults.standard.string(forKey: module.defaultsKey("style.\(source.rawValue)"))
		return raw.flatMap(MarqueeStyle.init(rawValue:)) ?? .brand
	}

	static func setStyle(_ style: MarqueeStyle, for source: MarqueeAlertSource) {
		UserDefaults.standard.set(style.rawValue, forKey: module.defaultsKey("style.\(source.rawValue)"))
	}

	static func customColor(for source: MarqueeAlertSource) -> NSColor {
		guard let hex = UserDefaults.standard.string(forKey: module.defaultsKey("color.\(source.rawValue)")),
			  let value = UInt32(hex, radix: 16) else { return source.defaultCustomColor }
		return rgb(value)
	}

	static func setCustomColor(_ color: NSColor, for source: MarqueeAlertSource) {
		guard let c = color.usingColorSpace(.sRGB) else { return }
		let hex = String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
		UserDefaults.standard.set(hex, forKey: module.defaultsKey("color.\(source.rawValue)"))
	}

	static func palette(for source: MarqueeAlertSource) -> MarqueePalette {
		switch style(for: source) {
		case .brand: return source.brandPalette
		case .rainbow: return .rainbow
		case .custom: return .single(customColor(for: source))
		}
	}

	/// Whether this source's alert is switched on (the module itself is checked separately).
	static func isSourceEnabled(_ source: MarqueeAlertSource) -> Bool {
		switch source {
		case .claude: return AIModuleRegistry.shared.claudeDesktop.setting("completionMarquee")
		case .antigravity: return true
		// Off until the user turns it on: it watches another app.
		case .wechat: return UserDefaults.standard.object(forKey: module.defaultsKey("wechat")) as? Bool ?? false
		}
	}

	private static var previewWorkItems: [DispatchWorkItem] = []

	static func cancelPreviewSequence() {
		previewWorkItems.forEach { $0.cancel() }
		previewWorkItems.removeAll()
	}

	static func preview(_ source: MarqueeAlertSource) {
		cancelPreviewSequence()
		RainbowMarqueeEdgeOverlay.shared.trigger(duration: 6.0, palette: palette(for: source))
	}

	/// Plays Claude -> Antigravity -> WeChat back-to-back on the Touch Bar so the user can compare all three live.
	static func previewAll(stepDuration: TimeInterval = 3.2) {
		DispatchQueue.main.async {
			cancelPreviewSequence()
			for (index, source) in MarqueeAlertSource.allCases.enumerated() {
				let item = DispatchWorkItem {
					RainbowMarqueeEdgeOverlay.shared.trigger(duration: stepDuration, palette: palette(for: source))
				}
				previewWorkItems.append(item)
				let delay = TimeInterval(index) * (stepDuration + 0.15)
				DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
			}
		}
	}

	/// Plays the alert if the marquee module and this source are on and the Touch Bar is visible.
	static func fire(_ source: MarqueeAlertSource) {
		DispatchQueue.main.async {
			guard module.isEnabled, isSourceEnabled(source),
				  !AppController.shared.isLocked,
				  !AppController.shared.isHiddenByUser else { return }
			cancelPreviewSequence()
			RainbowMarqueeEdgeOverlay.shared.trigger(duration: 6.0, palette: palette(for: source))
		}
	}
}

/// Watches the unread badge on WeChat's Dock icon through the Accessibility API
/// (the Dock's `AXStatusLabel`), and fires the green marquee when the count goes up.
internal final class WeChatBadgeWatcher {

	static let shared = WeChatBadgeWatcher()
	static let bundleIdentifiers: Set<String> = ["com.tencent.xinWeChat", "com.tencent.WeChat"]

	private let queue = DispatchQueue(label: "com.pigigaldi.pock.wechatBadge", qos: .utility)
	private var timer: DispatchSourceTimer?
	/// nil until the first read, so an existing badge at start-up doesn't fire.
	private var lastCount: Int?

	private init() {}

	/// Starts or stops polling to match the settings.
	func sync() {
		let wanted = AIModuleRegistry.shared.completionMarquee.isEnabled && MarqueeAlerts.isSourceEnabled(.wechat)
		queue.async { [weak self] in
			guard let self = self else { return }
			if wanted, self.timer == nil {
				self.lastCount = nil
				let timer = DispatchSource.makeTimerSource(queue: self.queue)
				timer.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(500))
				timer.setEventHandler { [weak self] in self?.poll() }
				timer.resume()
				self.timer = timer
			} else if !wanted, let timer = self.timer {
				timer.cancel()
				self.timer = nil
				self.lastCount = nil
			}
		}
	}

	private func poll() {
		let running = NSWorkspace.shared.runningApplications.contains {
			$0.bundleIdentifier.map(Self.bundleIdentifiers.contains) ?? false
		}
		guard running else { lastCount = 0; return }
		guard let count = readBadgeCount() else { return }
		defer { lastCount = count }
		guard let previous = lastCount, count > previous else { return }
		MarqueeAlerts.fire(.wechat)
	}

	/// 0 when WeChat's Dock icon has no badge, nil when the Dock can't be read.
	private func readBadgeCount() -> Int? {
		guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
		let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
		for list in children(of: dockElement) where string(list, kAXRoleAttribute) == (kAXListRole as String) {
			for item in children(of: list) where string(item, kAXSubroleAttribute) == "AXApplicationDockItem" {
				guard isWeChat(item) else { continue }
				guard let label = string(item, "AXStatusLabel"), !label.isEmpty else { return 0 }
				let digits = label.filter { $0.isNumber }
				// "•" or "99+" style labels: count as at least one / the shown number.
				return Int(digits) ?? 1
			}
		}
		return nil
	}

	private func isWeChat(_ item: AXUIElement) -> Bool {
		var value: CFTypeRef?
		if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &value) == .success,
		   let url = value as? URL ?? (value as? NSURL).map({ $0 as URL }) {
			if let bundle = Bundle(url: url)?.bundleIdentifier, Self.bundleIdentifiers.contains(bundle) { return true }
			if url.lastPathComponent == "WeChat.app" { return true }
		}
		let title = string(item, kAXTitleAttribute)
		return title == "微信" || title == "WeChat"
	}

	private func children(of element: AXUIElement) -> [AXUIElement] {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
		return value as? [AXUIElement] ?? []
	}

	private func string(_ element: AXUIElement, _ attribute: String) -> String? {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
		return value as? String
	}
}

/// Settings of the marquee module: one row per app (style + custom color + preview),
/// plus the WeChat on/off switch.
internal final class MarqueeAlertsSettingsViewController: NSViewController {

	private var stylePopups: [MarqueeAlertSource: NSPopUpButton] = [:]
	private var colorWells: [MarqueeAlertSource: NSColorWell] = [:]

	override func loadView() {
		let stack = NSStackView()
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 10
		stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)

		let header = NSTextField(labelWithString: "ai-module.completion-marquee.colors".localized)
		header.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
		stack.addArrangedSubview(header)

		let grid = NSGridView(numberOfColumns: 4, rows: 0)
		grid.rowSpacing = 8
		grid.columnSpacing = 10
		for source in MarqueeAlertSource.allCases {
			let label = NSTextField(labelWithString: source.titleKey.localized)
			let popup = NSPopUpButton(frame: .zero, pullsDown: false)
			MarqueeStyle.allCases.forEach { popup.addItem(withTitle: $0.titleKey.localized) }
			popup.selectItem(at: MarqueeStyle.allCases.firstIndex(of: MarqueeAlerts.style(for: source)) ?? 0)
			popup.target = self
			popup.action = #selector(didChangeStyle(_:))
			popup.identifier = NSUserInterfaceItemIdentifier(source.rawValue)
			let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 24))
			well.color = MarqueeAlerts.customColor(for: source)
			well.target = self
			well.action = #selector(didChangeColor(_:))
			well.identifier = NSUserInterfaceItemIdentifier(source.rawValue)
			well.widthAnchor.constraint(equalToConstant: 44).isActive = true
			well.heightAnchor.constraint(equalToConstant: 24).isActive = true
			let preview = NSButton(title: "menu.ai-tools.preview-marquee".localized, target: self, action: #selector(didTapPreview(_:)))
			preview.identifier = NSUserInterfaceItemIdentifier(source.rawValue)
			grid.addRow(with: [label, popup, well, preview])
			stylePopups[source] = popup
			colorWells[source] = well
		}
		stack.addArrangedSubview(grid)

		let wechat = NSButton(checkboxWithTitle: "ai-module.completion-marquee.wechat".localized, target: self, action: #selector(didToggleWeChat(_:)))
		wechat.state = MarqueeAlerts.isSourceEnabled(.wechat) ? .on : .off
		stack.addArrangedSubview(wechat)
		let note = NSTextField(wrappingLabelWithString: "ai-module.completion-marquee.wechat-note".localized)
		note.textColor = .secondaryLabelColor
		note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		note.preferredMaxLayoutWidth = 420
		stack.addArrangedSubview(note)

		view = stack
		updateWells()
	}

	private func source(of sender: NSView) -> MarqueeAlertSource? {
		return sender.identifier.flatMap { MarqueeAlertSource(rawValue: $0.rawValue) }
	}

	private func updateWells() {
		for (source, well) in colorWells {
			well.isEnabled = MarqueeAlerts.style(for: source) == .custom
		}
	}

	@objc private func didChangeStyle(_ sender: NSPopUpButton) {
		guard let source = source(of: sender) else { return }
		MarqueeAlerts.setStyle(MarqueeStyle.allCases[max(0, sender.indexOfSelectedItem)], for: source)
		updateWells()
		MarqueeAlerts.preview(source)
	}

	@objc private func didChangeColor(_ sender: NSColorWell) {
		guard let source = source(of: sender) else { return }
		MarqueeAlerts.setCustomColor(sender.color, for: source)
	}

	@objc private func didTapPreview(_ sender: NSButton) {
		guard let source = source(of: sender) else { return }
		MarqueeAlerts.preview(source)
	}

	@objc private func didToggleWeChat(_ sender: NSButton) {
		AIModuleRegistry.shared.completionMarquee.setSetting("wechat", sender.state == .on)
	}
}
