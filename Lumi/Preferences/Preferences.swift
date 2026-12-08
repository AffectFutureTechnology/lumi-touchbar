//
//  Preferences.swift
//  Pock
//
//  Created by Pierluigi Galdi on 02/05/21.
//

import AppKit

extension NSNotification.Name {
	static let shouldReloadLumi = NSNotification.Name("shouldReloadLumi")
	static let shouldEnableAutomaticUpdates = NSNotification.Name("shouldEnableAutomaticUpdates")
	static let didChangeEscapeKeySettings = NSNotification.Name("didChangeEscapeKeySettings")
}

internal enum EscapeKeyMode: String, CaseIterable {
	case always
	case onlyInApps
	case exceptInApps
	case never

	var title: String {
		switch self {
		case .always:
			return "escape-settings.mode.always".localized
		case .onlyInApps:
			return "escape-settings.mode.only-in-apps".localized
		case .exceptInApps:
			return "escape-settings.mode.except-in-apps".localized
		case .never:
			return "escape-settings.mode.never".localized
		}
	}

	var hint: String {
		switch self {
		case .always:
			return "escape-settings.mode.always.desc".localized
		case .onlyInApps:
			return "escape-settings.mode.only-in-apps.desc".localized
		case .exceptInApps:
			return "escape-settings.mode.except-in-apps.desc".localized
		case .never:
			return "escape-settings.mode.never.desc".localized
		}
	}
}

internal enum LayoutStyle: String {
	case fullWidth, withControlStrip
	var presentationMode: PresentationMode {
		switch self {
		case .withControlStrip:
			return .appWithControlStrip
		case .fullWidth:
			return .app
		}
	}
	var title: String {
		switch self {
		case .withControlStrip:
			return "layout-style.show-control-strip".localized
		case .fullWidth:
			return "layout-style.full-width".localized
		}
	}
}

internal struct Preferences {
	internal enum Keys: String {
		case allowBlankTouchBar
		case launchAtLogin
		case layoutStyle
		case mouseSupportEnabled
		case showTrackingArea
		case checkForUpdatesOnceADay
		case userDefinedPresentationMode
		case didShowOnBoard
        case showDebugConsoleOnLaunch
		case alwaysShowEscapeKey
		case escapeKeyMode
		case escapeKeyApps
		case escapeKeyWidth
		// Legacy AI switches: read once by AIModuleRegistry's migration, never written.
		case antigravityQuotaEnabled
		case antigravityQuotaShowCountdown
		case aiQuickBarsEnabled
		case aiCompletionMarqueeEnabled
	}
	static subscript<T>(_ key: Keys) -> T {
        get {
            // swiftlint:disable force_cast
            if key == .launchAtLogin {
                return LoginServiceKit().existsLoginItem(for: .main) as! T
            }
            guard let value = UserDefaults.standard.value(forKey: key.rawValue) as? T else {
                if T.self == LayoutStyle.self, let raw = UserDefaults.standard.value(forKey: key.rawValue) as? String {
                    return LayoutStyle(rawValue: raw) as! T
                }
                if T.self == PresentationMode.self, let raw = UserDefaults.standard.value(forKey: key.rawValue) as? String {
                    return PresentationMode(rawValue: raw) as! T
                }
                if T.self == EscapeKeyMode.self, let raw = UserDefaults.standard.value(forKey: key.rawValue) as? String {
                    return (EscapeKeyMode(rawValue: raw) ?? .always) as! T
                }
                switch key {
                case .allowBlankTouchBar:
                    return false as! T
                case .launchAtLogin:
                    fatalError("[Lumi][Internal-Error][Preferences.launchAtLogin]: Execution should not reach this point.")
                case .layoutStyle:
                    return LayoutStyle.withControlStrip as! T
                case .mouseSupportEnabled:
                    return true as! T
                case .showTrackingArea:
                    return false as! T
                case .checkForUpdatesOnceADay:
                    return false as! T
                case .userDefinedPresentationMode:
                    return PresentationMode.undefined as! T
                case .didShowOnBoard:
                    return false as! T
                case .showDebugConsoleOnLaunch:
                    return false as! T
                case .alwaysShowEscapeKey:
                    return true as! T
                case .escapeKeyMode:
                    let legacyEnabled: Bool = UserDefaults.standard.object(forKey: Keys.alwaysShowEscapeKey.rawValue) as? Bool ?? true
                    return (legacyEnabled ? EscapeKeyMode.always : EscapeKeyMode.never) as! T
                case .escapeKeyApps:
                    return [String]() as! T
                case .escapeKeyWidth:
                    return Double(64) as! T
                case .antigravityQuotaEnabled:
                    return true as! T
                case .antigravityQuotaShowCountdown:
                    return true as! T
                case .aiQuickBarsEnabled:
                    return true as! T
                case .aiCompletionMarqueeEnabled:
                    return true as! T
                }
            }
            return value
            // swiftlint:enable force_cast
        }
		set {
			if key == .launchAtLogin {
				if let boolValue = newValue as? Bool {
					if boolValue {
						LoginServiceKit().addLoginItem(for: .main)
					} else {
						LoginServiceKit().removeLoginItem(for: .main)
					}
				}
			} else if let mode = newValue as? EscapeKeyMode {
				UserDefaults.standard.setValue(mode.rawValue, forKey: key.rawValue)
			} else {
				UserDefaults.standard.setValue(newValue, forKey: key.rawValue)
			}
		}
	}

	static func shouldShowEscapeKey(for bundleIdentifier: String?) -> Bool {
		// The "esc" component in the widgets manager switches the key off everywhere.
		guard AIModuleRegistry.shared.escapeKey.isEnabled else {
			return false
		}
		let mode: EscapeKeyMode = Preferences[.escapeKeyMode]
		let apps: [String] = Preferences[.escapeKeyApps]
		switch mode {
		case .always:
			return true
		case .never:
			return false
		case .onlyInApps:
			guard let bundleId = bundleIdentifier else {
				return false
			}
			return apps.contains(bundleId)
		case .exceptInApps:
			guard let bundleId = bundleIdentifier else {
				return true
			}
			return !apps.contains(bundleId)
		}
	}
}

/// Export / import of Lumi's own settings as a plist file: esc rules, layout style, AI module
/// settings (marquee colors, added apps) and the saved Touch Bar layouts. Third-party widget
/// settings are left out on purpose: they may hold a widget's private data.
internal enum LumiPreset {

	static let format = "io.github.affectfuturetechnology.lumi.preset"

	/// Allowlist; applied on export and again on import, so a file can't set anything else.
	static func isPresetKey(_ key: String) -> Bool {
		let plain: [Preferences.Keys] = [.escapeKeyMode, .escapeKeyApps, .escapeKeyWidth, .layoutStyle,
										 .mouseSupportEnabled, .allowBlankTouchBar, .userDefinedPresentationMode]
		return plain.contains { $0.rawValue == key } || key.hasPrefix("aiModule.") || key.hasPrefix("NSTouchBarConfig: ")
	}

	static func exportData() throws -> Data {
		let all = UserDefaults.standard.dictionaryRepresentation()
		let values = all.filter { isPresetKey($0.key) }
		return try PropertyListSerialization.data(fromPropertyList: ["format": format, "version": 1, "values": values],
												  format: .xml, options: 0)
	}

	/// Returns how many settings were applied.
	@discardableResult
	static func importData(_ data: Data) throws -> Int {
		guard let root = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
			  root["format"] as? String == format,
			  let values = root["values"] as? [String: Any] else {
			throw CocoaError(.fileReadCorruptFile)
		}
		let accepted = values.filter { isPresetKey($0.key) }
		accepted.forEach { UserDefaults.standard.set($0.value, forKey: $0.key) }
		NotificationCenter.default.post(name: .didChangeEscapeKeySettings, object: nil)
		NotificationCenter.default.post(name: .didChangeAIModuleSettings, object: nil)
		NotificationCenter.default.post(name: .shouldReloadLumi, object: nil)
		DockBadgeWatcher.shared.sync()
		return accepted.count
	}

	static func runExportPanel() {
		NSApp.activate(ignoringOtherApps: true)
		let panel = NSSavePanel()
		panel.nameFieldStringValue = "Lumi-preset.plist"
		panel.allowedFileTypes = ["plist"]
		guard panel.runModal() == .OK, let url = panel.url else { return }
		do {
			try exportData().write(to: url, options: .atomic)
		} catch {
			NSAlert(error: error).runModal()
		}
	}

	static func runImportPanel() {
		NSApp.activate(ignoringOtherApps: true)
		let panel = NSOpenPanel()
		panel.allowedFileTypes = ["plist"]
		panel.allowsMultipleSelection = false
		guard panel.runModal() == .OK, let url = panel.url else { return }
		do {
			let count = try importData(Data(contentsOf: url))
			let alert = NSAlert()
			alert.messageText = String(format: "preset.imported".localized, count)
			alert.runModal()
		} catch {
			let alert = NSAlert()
			alert.messageText = "preset.invalid".localized
			alert.runModal()
		}
	}
}
