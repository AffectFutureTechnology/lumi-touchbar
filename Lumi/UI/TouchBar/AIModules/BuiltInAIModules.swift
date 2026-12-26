//
//  BuiltInAIModules.swift
//  Pock
//

import Cocoa

private func symbol(_ name: String) -> NSImage? {
	if #available(macOS 11, *) {
		return NSImage(systemSymbolName: name, accessibilityDescription: nil)
	}
	return nil
}

/// The `esc` key on the left of every bar. Off hides it everywhere; its settings are the
/// existing per-app rules (always / only in these apps / except these apps / never).
internal final class EscapeKeyAIModule: AIModule {
	let id = "escapeKey"
	var name: String { return "ai-module.escape-key.name".localized }
	var summary: String { return "ai-module.escape-key.desc".localized }
	var icon: NSImage? { return symbol("escape") }
	func makeSettingsViewController() -> NSViewController? {
		return EscapeKeySettingsViewController()
	}
}

/// The "Dock" button that leaves an AI bar and goes back to the main Dock bar.
internal final class DockButtonAIModule: AIModule {
	let id = "dockButton"
	var name: String { return "ai-module.dock-button.name".localized }
	var summary: String { return "ai-module.dock-button.desc".localized }
	var icon: NSImage? { return symbol("dock.rectangle") }
}

internal final class AntigravityAIModule: AIModule {
	let id = "antigravity"
	var name: String { return "ai-module.antigravity.name".localized }
	var summary: String { return "ai-module.antigravity.desc".localized }
	var icon: NSImage? { return symbol("gauge") }
	var triggerBundleIdentifiers: Set<String> { return AntigravityQuotaService.antigravityBundleIdentifiers }
	var legacyKeys: [String: String] {
		return ["enabled": Preferences.Keys.antigravityQuotaEnabled.rawValue,
				"showCountdown": Preferences.Keys.antigravityQuotaShowCountdown.rawValue]
	}
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? {
		let controller: AntigravityQuotaTouchBarController = AntigravityQuotaTouchBarController.load()
		return controller
	}
	func makeSettingsViewController() -> NSViewController? {
		return AIModuleSettingsViewController(module: self, toggles: [("showCountdown", "menu.ai-tools.antigravity-countdown")])
	}
}

internal final class ClaudeDesktopAIModule: AIModule {
	let id = "claudeDesktop"
	var name: String { return "ai-module.claude-desktop.name".localized }
	var summary: String { return "ai-module.claude-desktop.desc".localized }
	var icon: NSImage? { return symbol("sparkles") }
	var triggerBundleIdentifiers: Set<String> { return [ClaudeDesktopStatusService.bundleIdentifier] }
	// The Claude panel used to be switched by the quick bars toggle.
	var legacyKeys: [String: String] { return ["enabled": Preferences.Keys.aiQuickBarsEnabled.rawValue] }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? {
		let controller: ClaudeDesktopTouchBarController = ClaudeDesktopTouchBarController.load()
		return controller
	}
	func makeSettingsViewController() -> NSViewController? {
		return AIModuleSettingsViewController(module: self, toggles: [
			("completionMarquee", "ai-module.claude-desktop.completion-marquee")
		])
	}
}

internal final class WorkBuddyCNAIModule: AIModule {
	let id = "workbuddyCN"
	var name: String { return "ai-module.workbuddy-cn.name".localized }
	var summary: String { return "ai-module.workbuddy-cn.desc".localized }
	var icon: NSImage? { return symbol("doc.text") }
	var triggerBundleIdentifiers: Set<String> { return [WorkBuddyEdition.domestic.bundleIdentifier] }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? {
		let controller: WorkBuddyTouchBarController = WorkBuddyTouchBarController.load()
		controller.edition = .domestic
		return controller
	}
	func makeSettingsViewController() -> NSViewController? {
		return AIModuleSettingsViewController(module: self, toggles: [
			("completionMarquee", "ai-module.claude-desktop.completion-marquee")
		])
	}
}

internal final class WorkBuddyIntlAIModule: AIModule {
	let id = "workbuddyIntl"
	var name: String { return "ai-module.workbuddy-intl.name".localized }
	var summary: String { return "ai-module.workbuddy-intl.desc".localized }
	var icon: NSImage? { return symbol("globe") }
	var triggerBundleIdentifiers: Set<String> { return [WorkBuddyEdition.international.bundleIdentifier] }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? {
		let controller: WorkBuddyTouchBarController = WorkBuddyTouchBarController.load()
		controller.edition = .international
		return controller
	}
	func makeSettingsViewController() -> NSViewController? {
		return AIModuleSettingsViewController(module: self, toggles: [
			("completionMarquee", "ai-module.claude-desktop.completion-marquee")
		])
	}
}

internal final class AIQuickBarAIModule: AIModule {
	let id = "aiQuickBar"
	var name: String { return "ai-module.quick-bar.name".localized }
	var summary: String { return "ai-module.quick-bar.desc".localized }
	var icon: NSImage? { return symbol("bolt") }
	var triggerBundleIdentifiers: Set<String> {
		return AIAppProfile.allProfiles.reduce(into: Set<String>()) { $0.formUnion($1.bundleIdentifiers) }
	}
	var legacyKeys: [String: String] { return ["enabled": Preferences.Keys.aiQuickBarsEnabled.rawValue] }
	func makeOverlay(for bundleIdentifier: String) -> AIOverlayTouchBarController? {
		guard let profile = AIAppProfile.profile(for: bundleIdentifier) else { return nil }
		let controller: AIQuickBarTouchBarController = AIQuickBarTouchBarController.load()
		controller.profile = profile
		return controller
	}
}

internal final class CompletionMarqueeAIModule: AIModule {
	let id = "completionMarquee"
	var name: String { return "ai-module.completion-marquee.name".localized }
	var summary: String { return "ai-module.completion-marquee.desc".localized }
	var icon: NSImage? { return symbol("rays") }
	var legacyKeys: [String: String] { return ["enabled": Preferences.Keys.aiCompletionMarqueeEnabled.rawValue] }
	func makeSettingsViewController() -> NSViewController? {
		return MarqueeAlertsSettingsViewController()
	}
}

/// Checkbox list for a module's Bool settings, shown in the widgets manager's preferences area.
internal final class AIModuleSettingsViewController: NSViewController {

	private let module: AIModule
	private let toggles: [(setting: String, titleKey: String)]
	private let action: (titleKey: String, run: () -> Void)?

	init(module: AIModule, toggles: [(String, String)], action: (String, () -> Void)? = nil) {
		self.module = module
		self.toggles = toggles.map { (setting: $0.0, titleKey: $0.1) }
		self.action = action.map { (titleKey: $0.0, run: $0.1) }
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func loadView() {
		let stack = NSStackView()
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 10
		stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
		for (index, toggle) in toggles.enumerated() {
			let box = NSButton(checkboxWithTitle: toggle.titleKey.localized, target: self, action: #selector(didToggle(_:)))
			box.tag = index
			box.state = module.setting(toggle.setting) ? .on : .off
			stack.addArrangedSubview(box)
		}
		if let action = action {
			stack.addArrangedSubview(NSButton(title: action.titleKey.localized, target: self, action: #selector(didTapAction)))
		}
		view = stack
	}

	@objc private func didToggle(_ sender: NSButton) {
		module.setSetting(toggles[sender.tag].setting, sender.state == .on)
	}

	@objc private func didTapAction() {
		action?.run()
	}
}
