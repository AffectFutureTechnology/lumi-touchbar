//
//  Preferences.swift
//  Pock
//
//  Created by Pierluigi Galdi on 02/05/21.
//

import Foundation

extension NSNotification.Name {
	static let shouldReloadPock = NSNotification.Name("shouldReloadPock")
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
                    fatalError("[Pock][Internal-Error][Preferences.launchAtLogin]: Execution should not reach this point.")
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
