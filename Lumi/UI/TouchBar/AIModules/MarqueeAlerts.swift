//
//  MarqueeAlerts.swift
//  Pock
//
//  Per-app colors for the completion marquee, the WeChat new-message alert, and
//  apps the user adds with "+" (alert when their Dock badge count goes up).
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

	/// Whether automatic alerts skip firing while the triggering app is already frontmost.
	static var onlyWhenInBackground: Bool {
		get { return UserDefaults.standard.object(forKey: module.defaultsKey("onlyWhenInBackground")) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: module.defaultsKey("onlyWhenInBackground")) }
	}

	private static func bundleIdentifiers(for source: MarqueeAlertSource) -> Set<String> {
		switch source {
		case .claude: return [ClaudeDesktopStatusService.bundleIdentifier]
		case .antigravity: return AntigravityQuotaService.antigravityBundleIdentifiers
		case .wechat: return DockBadgeWatcher.weChatBundleIdentifiers
		}
	}

	private static func isFrontmost(_ bundleIds: Set<String>) -> Bool {
		guard let active = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
		return bundleIds.contains(active)
	}

	/// Plays the alert if the marquee module and this source are on and the Touch Bar is visible.
	static func fire(_ source: MarqueeAlertSource) {
		DispatchQueue.main.async {
			guard isSourceEnabled(source) else { return }
			if onlyWhenInBackground, isFrontmost(bundleIdentifiers(for: source)) { return }
			play(palette(for: source), allowWhenBarHidden: false)
		}
	}

	/// Plays a glow if the marquee module is on and the screen isn't locked.
	/// Automatic alerts respect `isHiddenByUser` unless screen-edge glow is explicitly Always / All Screens;
	/// explicit `lumi://glow` URLs still play on screen edge when the bar is hidden.
	static func play(_ palette: MarqueePalette, duration: TimeInterval = 6.0, allowWhenBarHidden: Bool = true) {
		DispatchQueue.main.async {
			guard module.isEnabled, !AppController.shared.isLocked else { return }
			if AppController.shared.isHiddenByUser && !allowWhenBarHidden {
				let edgeMode = ScreenEdgeGlowMode.current
				guard edgeMode == .always || edgeMode == .allScreens else { return }
			}
			cancelPreviewSequence()
			RainbowMarqueeEdgeOverlay.shared.trigger(duration: duration, palette: palette)
		}
	}

	/// `lumi://glow?app=claude|antigravity|wechat|rainbow|<bundle id of an added app>&color=RRGGBB&duration=6`
	/// (all optional). Anything can open this URL, so it only ever plays a short glow.
	static func handle(url: URL) {
		guard url.scheme?.lowercased() == "lumi", url.host?.lowercased() == "glow" else { return }
		var query: [String: String] = [:]
		URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.forEach { query[$0.name.lowercased()] = $0.value }
		play(urlPalette(app: query["app"], color: query["color"]),
			 duration: min(30, max(1.5, query["duration"].flatMap(Double.init) ?? 6)))
	}

	static func urlPalette(app: String?, color: String?) -> MarqueePalette {
		if let hex = color?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), hex.count == 6, let value = UInt32(hex, radix: 16) {
			return .single(rgb(value))
		}
		guard let app = app?.lowercased() else { return .rainbow }
		if let source = MarqueeAlertSource(rawValue: app) { return palette(for: source) }
		if let custom = customApps.first(where: { $0.bundleIdentifier.lowercased() == app }) { return custom.palette }
		return .rainbow
	}
}

/// An app the user added with "+": alerts when the unread badge on its Dock icon goes up.
internal struct MarqueeCustomApp: Equatable {
	var bundleIdentifier: String
	var name: String
	var path: String
	var colorHex: String
	var enabled: Bool

	var color: NSColor { return rgb(UInt32(colorHex, radix: 16) ?? 0x0A84FF) }
	var palette: MarqueePalette { return .single(color) }

	fileprivate var dictionary: [String: Any] {
		return ["bundleIdentifier": bundleIdentifier, "name": name, "path": path, "color": colorHex, "enabled": enabled]
	}

	fileprivate init?(dictionary: [String: Any]) {
		guard let id = dictionary["bundleIdentifier"] as? String, !id.isEmpty else { return nil }
		bundleIdentifier = id
		name = dictionary["name"] as? String ?? id
		path = dictionary["path"] as? String ?? ""
		colorHex = dictionary["color"] as? String ?? "0A84FF"
		enabled = dictionary["enabled"] as? Bool ?? true
	}

	init(bundleIdentifier: String, name: String, path: String, colorHex: String) {
		self.bundleIdentifier = bundleIdentifier
		self.name = name
		self.path = path
		self.colorHex = colorHex
		self.enabled = true
	}
}

internal func marqueeHex(_ color: NSColor) -> String? {
	guard let c = color.usingColorSpace(.sRGB) else { return nil }
	return String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
}

/// Samples an app's icon into a 32x32 bitmap and returns the dominant vibrant hue as RRGGBB,
/// boosted slightly so it glows nicely on a dark Touch Bar or screen edge.
internal func dominantIconColorHex(forAppAt path: String) -> String {
	let icon = NSWorkspace.shared.icon(forFile: path)
	let size = 32
	var pixels = [UInt8](repeating: 0, count: size * size * 4)
	let colorSpace = CGColorSpaceCreateDeviceRGB()
	guard let ctx = CGContext(
		data: &pixels,
		width: size,
		height: size,
		bitsPerComponent: 8,
		bytesPerRow: size * 4,
		space: colorSpace,
		bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
	) else { return "0A84FF" }

	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
	icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
	NSGraphicsContext.restoreGraphicsState()

	struct Bin { var weight: CGFloat = 0; var r: CGFloat = 0; var g: CGFloat = 0; var b: CGFloat = 0 }
	var bins = [Bin](repeating: Bin(), count: 12)

	for i in stride(from: 0, to: pixels.count, by: 4) {
		let a = CGFloat(pixels[i + 3]) / 255.0
		guard a > 0.4 else { continue }
		// Un-premultiply RGB
		let r = min(1.0, CGFloat(pixels[i]) / 255.0 / a)
		let g = min(1.0, CGFloat(pixels[i + 1]) / 255.0 / a)
		let b = min(1.0, CGFloat(pixels[i + 2]) / 255.0 / a)
		let maxC = max(r, g, b)
		let minC = min(r, g, b)
		let delta = maxC - minC
		let sat = maxC > 0 ? delta / maxC : 0
		// Ignore neutral whites, grays and very dark shadows.
		guard sat > 0.22, maxC > 0.18 else { continue }
		var hue: CGFloat = 0
		if delta > 0 {
			if maxC == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
			else if maxC == g { hue = (b - r) / delta + 2 }
			else { hue = (r - g) / delta + 4 }
			hue /= 6.0
			if hue < 0 { hue += 1.0 }
		}
		let idx = min(11, Int(hue * 12.0))
		let weight = sat * sat * maxC * a
		bins[idx].weight += weight
		bins[idx].r += r * weight
		bins[idx].g += g * weight
		bins[idx].b += b * weight
	}

	guard let best = bins.max(by: { $0.weight < $1.weight }), best.weight > 0.5 else {
		return "0A84FF"
	}
	let raw = NSColor(srgbRed: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight, alpha: 1)
	var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
	raw.getHue(&h, saturation: &s, brightness: &br, alpha: &al)
	let boosted = NSColor(calibratedHue: h, saturation: max(s, 0.72), brightness: max(br, 0.78), alpha: 1)
	return marqueeHex(boosted) ?? "0A84FF"
}

internal extension MarqueeAlerts {

	private static var customAppsKey: String { return AIModuleRegistry.shared.completionMarquee.defaultsKey("customApps") }

	static var customApps: [MarqueeCustomApp] {
		get {
			let raw = UserDefaults.standard.array(forKey: customAppsKey) as? [[String: Any]] ?? []
			return raw.compactMap(MarqueeCustomApp.init(dictionary:))
		}
		set {
			UserDefaults.standard.set(newValue.map { $0.dictionary }, forKey: customAppsKey)
			DockBadgeWatcher.shared.sync()
		}
	}

	static func previewCustom(_ app: MarqueeCustomApp) {
		cancelPreviewSequence()
		RainbowMarqueeEdgeOverlay.shared.trigger(duration: 6.0, palette: app.palette)
	}

	static func fireCustom(bundleIdentifier: String) {
		DispatchQueue.main.async {
			guard let app = customApps.first(where: { $0.bundleIdentifier == bundleIdentifier && $0.enabled }) else { return }
			if onlyWhenInBackground, isFrontmost([bundleIdentifier]) { return }
			play(app.palette, allowWhenBarHidden: false)
		}
	}
}

/// Watches the unread badges on Dock icons through the Accessibility API (the Dock's
/// `AXStatusLabel`) for WeChat and the apps added with "+", and fires that app's marquee
/// when its count goes up. Only the badge text is read, never the app's content.
internal final class DockBadgeWatcher {

	static let shared = DockBadgeWatcher()
	static let weChatBundleIdentifiers: Set<String> = ["com.tencent.xinWeChat", "com.tencent.WeChat"]

	private let queue = DispatchQueue(label: "io.github.affectfuturetechnology.lumi.dockBadges", qos: .utility)
	private var timer: DispatchSourceTimer?
	/// Watched bundle id -> last badge count. A missing entry means "not read yet",
	/// so a badge already showing when watching starts doesn't fire.
	private var lastCounts: [String: Int] = [:]
	private var watched: Set<String> = []

	private init() {}

	/// Starts, updates or stops polling to match the settings.
	func sync() {
		var ids = Set<String>()
		if AIModuleRegistry.shared.completionMarquee.isEnabled {
			if MarqueeAlerts.isSourceEnabled(.wechat) { ids.formUnion(Self.weChatBundleIdentifiers) }
			ids.formUnion(MarqueeAlerts.customApps.filter { $0.enabled }.map { $0.bundleIdentifier })
		}
		queue.async { [weak self] in
			guard let self = self else { return }
			self.watched = ids
			self.lastCounts = self.lastCounts.filter { ids.contains($0.key) }
			if !ids.isEmpty, self.timer == nil {
				let timer = DispatchSource.makeTimerSource(queue: self.queue)
				timer.schedule(deadline: .now(), repeating: .seconds(2), leeway: .milliseconds(500))
				timer.setEventHandler { [weak self] in self?.poll() }
				timer.resume()
				self.timer = timer
			} else if ids.isEmpty, let timer = self.timer {
				timer.cancel()
				self.timer = nil
				self.lastCounts = [:]
			}
		}
	}

	private func poll() {
		guard !watched.isEmpty, let counts = readBadgeCounts() else { return }
		for id in watched {
			// Not in the Dock (not running / not kept) counts as no badge.
			let count = counts[id] ?? 0
			defer { lastCounts[id] = count }
			guard let previous = lastCounts[id], count > previous else { continue }
			if Self.weChatBundleIdentifiers.contains(id) {
				MarqueeAlerts.fire(.wechat)
			} else {
				MarqueeAlerts.fireCustom(bundleIdentifier: id)
			}
		}
	}

	/// Badge count per watched bundle id found in the Dock; nil when the Dock can't be read.
	private func readBadgeCounts() -> [String: Int]? {
		guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
		let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
		var result: [String: Int] = [:]
		var sawList = false
		for list in children(of: dockElement) where string(list, kAXRoleAttribute) == (kAXListRole as String) {
			sawList = true
			for item in children(of: list) where string(item, kAXSubroleAttribute) == "AXApplicationDockItem" {
				guard let id = bundleIdentifier(of: item), watched.contains(id) else { continue }
				guard let label = string(item, "AXStatusLabel"), !label.isEmpty else { result[id] = 0; continue }
				let digits = label.filter { $0.isNumber }
				// "•" or "99+" style labels: count as at least one / the shown number.
				result[id] = Int(digits) ?? 1
			}
		}
		return sawList ? result : nil
	}

	private func bundleIdentifier(of item: AXUIElement) -> String? {
		var value: CFTypeRef?
		if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &value) == .success,
		   let url = value as? URL ?? (value as? NSURL).map({ $0 as URL }),
		   let id = Bundle(url: url)?.bundleIdentifier {
			return id
		}
		let title = string(item, kAXTitleAttribute)
		if title == "微信" || title == "WeChat" { return "com.tencent.xinWeChat" }
		return nil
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

/// Settings of the marquee module: one row per built-in app (style + custom color + preview),
/// the WeChat on/off switch, and the apps the user adds with "+".
internal final class MarqueeAlertsSettingsViewController: NSViewController {

	private var stylePopups: [MarqueeAlertSource: NSPopUpButton] = [:]
	private var colorWells: [MarqueeAlertSource: NSColorWell] = [:]
	private let customGrid = NSGridView(numberOfColumns: 5, rows: 0)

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

		let edgeLabel = NSTextField(labelWithString: "ai-module.completion-marquee.screen-edge".localized)
		let edgePopup = NSPopUpButton(frame: .zero, pullsDown: false)
		ScreenEdgeGlowMode.allCases.forEach { edgePopup.addItem(withTitle: $0.titleKey.localized) }
		edgePopup.selectItem(at: ScreenEdgeGlowMode.allCases.firstIndex(of: .current) ?? 0)
		edgePopup.target = self
		edgePopup.action = #selector(didChangeScreenEdge(_:))
		let edgeRow = NSStackView(views: [edgeLabel, edgePopup])
		edgeRow.spacing = 10
		stack.addArrangedSubview(edgeRow)

		let onlyBg = NSButton(checkboxWithTitle: "ai-module.completion-marquee.only-background".localized, target: self, action: #selector(didToggleOnlyBackground(_:)))
		onlyBg.state = MarqueeAlerts.onlyWhenInBackground ? .on : .off
		stack.addArrangedSubview(onlyBg)
		let onlyBgNote = NSTextField(wrappingLabelWithString: "ai-module.completion-marquee.only-background-note".localized)
		onlyBgNote.textColor = .secondaryLabelColor
		onlyBgNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		onlyBgNote.preferredMaxLayoutWidth = 420
		stack.addArrangedSubview(onlyBgNote)

		let wechat = NSButton(checkboxWithTitle: "ai-module.completion-marquee.wechat".localized, target: self, action: #selector(didToggleWeChat(_:)))
		wechat.state = MarqueeAlerts.isSourceEnabled(.wechat) ? .on : .off
		stack.addArrangedSubview(wechat)
		let note = NSTextField(wrappingLabelWithString: "ai-module.completion-marquee.wechat-note".localized)
		note.textColor = .secondaryLabelColor
		note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		note.preferredMaxLayoutWidth = 420
		stack.addArrangedSubview(note)

		stack.setCustomSpacing(18, after: note)
		let customHeader = NSTextField(labelWithString: "ai-module.completion-marquee.custom-apps".localized)
		customHeader.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
		stack.addArrangedSubview(customHeader)
		let customNote = NSTextField(wrappingLabelWithString: "ai-module.completion-marquee.custom-apps-note".localized)
		customNote.textColor = .secondaryLabelColor
		customNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		customNote.preferredMaxLayoutWidth = 420
		stack.addArrangedSubview(customNote)
		customGrid.rowSpacing = 8
		customGrid.columnSpacing = 10
		stack.addArrangedSubview(customGrid)
		let add = NSButton(title: "ai-module.completion-marquee.add-app".localized, target: self, action: #selector(didTapAddApp))
		if #available(macOS 11.0, *), let plus = NSImage(systemSymbolName: "plus", accessibilityDescription: nil) {
			add.image = plus
			add.imagePosition = .imageLeading
		}
		stack.addArrangedSubview(add)

		let scroll = NSScrollView()
		scroll.drawsBackground = false
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true
		scroll.borderType = .noBorder
		let doc = FlippedMarqueeDocumentView()
		doc.translatesAutoresizingMaskIntoConstraints = false
		stack.translatesAutoresizingMaskIntoConstraints = false
		doc.addSubview(stack)
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: doc.topAnchor),
			stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: doc.trailingAnchor),
			stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor)
		])
		scroll.documentView = doc
		NSLayoutConstraint.activate([
			doc.widthAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.widthAnchor)
		])

		view = scroll
		updateWells()
		reloadCustomApps()
	}

	// MARK: Apps added with "+"

	private func reloadCustomApps() {
		while customGrid.numberOfRows > 0 { customGrid.removeRow(at: 0) }
		for (index, app) in MarqueeAlerts.customApps.enumerated() {
			let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: app.path))
			icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
			icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
			let toggle = NSButton(checkboxWithTitle: app.name, target: self, action: #selector(didToggleCustomApp(_:)))
			toggle.state = app.enabled ? .on : .off
			toggle.tag = index
			let well = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 24))
			well.color = app.color
			well.target = self
			well.action = #selector(didChangeCustomColor(_:))
			well.tag = index
			well.widthAnchor.constraint(equalToConstant: 44).isActive = true
			well.heightAnchor.constraint(equalToConstant: 24).isActive = true
			let preview = NSButton(title: "menu.ai-tools.preview-marquee".localized, target: self, action: #selector(didTapCustomPreview(_:)))
			preview.tag = index
			let remove = NSButton(title: "", target: self, action: #selector(didTapRemoveApp(_:)))
			if #available(macOS 11.0, *), let minus = NSImage(systemSymbolName: "minus", accessibilityDescription: "ai-module.completion-marquee.remove-app".localized) {
				remove.image = minus
			} else {
				remove.title = "-"
			}
			remove.toolTip = "ai-module.completion-marquee.remove-app".localized
			remove.tag = index
			customGrid.addRow(with: [icon, toggle, well, preview, remove])
		}
	}

	private func updateCustomApp(at index: Int, _ change: (inout MarqueeCustomApp) -> Void) {
		var apps = MarqueeAlerts.customApps
		guard apps.indices.contains(index) else { return }
		change(&apps[index])
		MarqueeAlerts.customApps = apps
	}

	@objc private func didTapAddApp() {
		let panel = NSOpenPanel()
		panel.title = "ai-module.completion-marquee.add-app".localized
		panel.allowedFileTypes = ["app"]
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		panel.directoryURL = URL(fileURLWithPath: "/Applications")
		guard panel.runModal() == .OK else { return }
		var apps = MarqueeAlerts.customApps
		let builtIn = DockBadgeWatcher.weChatBundleIdentifiers
		var added: [MarqueeCustomApp] = []
		for url in panel.urls {
			guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
				  !builtIn.contains(id), !apps.contains(where: { $0.bundleIdentifier == id }) else { continue }
			let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
			let hex = dominantIconColorHex(forAppAt: url.path)
			let entry = MarqueeCustomApp(bundleIdentifier: id, name: name, path: url.path, colorHex: hex)
			apps.append(entry)
			added.append(entry)
		}
		MarqueeAlerts.customApps = apps
		reloadCustomApps()
		if let first = added.first {
			MarqueeAlerts.previewCustom(first)
		}
	}

	@objc private func didTapRemoveApp(_ sender: NSButton) {
		var apps = MarqueeAlerts.customApps
		guard apps.indices.contains(sender.tag) else { return }
		apps.remove(at: sender.tag)
		MarqueeAlerts.customApps = apps
		reloadCustomApps()
	}

	@objc private func didToggleCustomApp(_ sender: NSButton) {
		updateCustomApp(at: sender.tag) { $0.enabled = sender.state == .on }
	}

	@objc private func didChangeCustomColor(_ sender: NSColorWell) {
		guard let hex = marqueeHex(sender.color) else { return }
		updateCustomApp(at: sender.tag) { $0.colorHex = hex }
	}

	@objc private func didTapCustomPreview(_ sender: NSButton) {
		let apps = MarqueeAlerts.customApps
		guard apps.indices.contains(sender.tag) else { return }
		MarqueeAlerts.previewCustom(apps[sender.tag])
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

	@objc private func didChangeScreenEdge(_ sender: NSPopUpButton) {
		ScreenEdgeGlowMode.current = ScreenEdgeGlowMode.allCases[max(0, sender.indexOfSelectedItem)]
		if ScreenEdgeGlowMode.current != .off { MarqueeAlerts.preview(.claude) }
	}

	@objc private func didToggleOnlyBackground(_ sender: NSButton) {
		MarqueeAlerts.onlyWhenInBackground = sender.state == .on
	}

	@objc private func didToggleWeChat(_ sender: NSButton) {
		AIModuleRegistry.shared.completionMarquee.setSetting("wechat", sender.state == .on)
	}
}

private final class FlippedMarqueeDocumentView: NSView {
	override var isFlipped: Bool { return true }
}
