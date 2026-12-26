//
//  AIModule.swift
//  Pock
//
//  Built-in AI modules (Antigravity panel, Claude Desktop panel, quick bars, completion marquee),
//  managed from the "AI Widgets" section of the widgets manager.
//

import Cocoa

extension NSNotification.Name {
	/// Posted when an AI module is turned on/off or one of its settings changes.
	static let didChangeAIModuleSettings = NSNotification.Name("didChangeAIModuleSettings")
}

internal protocol AIModule: AnyObject {
	/// Stable id, used in Defaults keys: `aiModule.<id>.<setting>`.
	var id: String { get }
	var name: String { get }
	var icon: NSImage? { get }
	var summary: String { get }
	/// Frontmost apps for which this module takes over the whole Touch Bar.
	var triggerBundleIdentifiers: Set<String> { get }
	/// Legacy `Preferences` keys to copy once into this module's settings: setting name -> old key.
	var legacyKeys: [String: String] { get }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController?
	func makeSettingsViewController() -> NSViewController?
}

extension AIModule {

	var triggerBundleIdentifiers: Set<String> { return [] }
	var legacyKeys: [String: String] { return [:] }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? { return nil }
	func makeSettingsViewController() -> NSViewController? { return nil }

	func defaultsKey(_ setting: String) -> String {
		return "aiModule.\(id).\(setting)"
	}

	/// Every module setting is a Bool that defaults to `true`.
	func setting(_ name: String) -> Bool {
		return UserDefaults.standard.object(forKey: defaultsKey(name)) as? Bool ?? true
	}

	func setSetting(_ name: String, _ value: Bool) {
		UserDefaults.standard.set(value, forKey: defaultsKey(name))
		NotificationCenter.default.post(name: .didChangeAIModuleSettings, object: self)
	}

	var isEnabled: Bool {
		get { return setting("enabled") }
		set { setSetting("enabled", newValue) }
	}
}

internal final class AIModuleRegistry {

	static let shared = AIModuleRegistry()

	let escapeKey = EscapeKeyAIModule()
	let dockButton = DockButtonAIModule()
	let antigravity = AntigravityAIModule()
	let claudeDesktop = ClaudeDesktopAIModule()
	let workbuddyCN = WorkBuddyCNAIModule()
	let workbuddyIntl = WorkBuddyIntlAIModule()
	let quickBar = AIQuickBarAIModule()
	let completionMarquee = CompletionMarqueeAIModule()

	/// Order is overlay priority (esc / Dock take over no app, they are listed first in the manager).
	let modules: [AIModule]

	private init() {
		modules = [escapeKey, dockButton, antigravity, claudeDesktop, workbuddyCN, workbuddyIntl, quickBar, completionMarquee]
		migrateLegacyPreferences()
	}

	/// The enabled module that takes over the Touch Bar for the given frontmost app, if any.
	func overlayModule(for bundleIdentifier: String?) -> AIModule? {
		guard let id = bundleIdentifier else { return nil }
		return modules.first { $0.isEnabled && $0.triggerBundleIdentifiers.contains(id) }
	}

	/// Copies old scattered switches into the new keys the first time; old keys are never written again.
	private func migrateLegacyPreferences() {
		let defaults = UserDefaults.standard
		for module in modules {
			for (setting, legacyKey) in module.legacyKeys where defaults.object(forKey: module.defaultsKey(setting)) == nil {
				if let old = defaults.object(forKey: legacyKey) as? Bool {
					defaults.set(old, forKey: module.defaultsKey(setting))
				}
			}
		}
	}
}
