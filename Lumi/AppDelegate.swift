//
//  AppDelegate.swift
//  Pock
//
//  Created by Pierluigi Galdi on 09/03/21.
//

import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {

	/// MenuBar item and menu
	private let mainBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
	private let mainBarMenu = NSMenu(title: "Lumi")
	
	private var preferencesMenuItem: NSMenuBadgeItem!
	private var manageWidgetsMenuItem: NSMenuBadgeItem!
	private var claudeSelfCheckMenuItem: NSMenuBadgeItem!

	func applicationWillFinishLaunching(_ notification: Notification) {
		migrateFromLegacyPockIfNeeded()
		migrateTouchBarLayoutIfNeeded()
	}

	/// The main bar's customization identifier and its esc item were renamed from Pock to Lumi;
	/// carry the saved layout (NSTouchBarConfig) over so the user's widget order survives.
	private func migrateTouchBarLayoutIfNeeded() {
		let defaults = UserDefaults.standard
		let oldKey = "NSTouchBarConfig: PockTouchBarController"
		let newKey = "NSTouchBarConfig: \(NSTouchBar.CustomizationIdentifier.lumiTouchBarController)"
		guard defaults.object(forKey: newKey) == nil, var config = defaults.dictionary(forKey: oldKey) else { return }
		let oldEscape = "com.pigigaldi.pock.escape"
		let newEscape = NSTouchBarItem.Identifier.lumiEscape.rawValue
		for (key, value) in config {
			if let items = value as? [String] {
				config[key] = items.map { $0 == oldEscape ? newEscape : $0 }
			}
		}
		defaults.set(config, forKey: newKey)
	}

	/// One-time import of settings and widgets from the old shared Pock bundle ID / folder,
	/// so Lumi no longer depends on files an official Pock uninstall would wipe. Copies, never moves.
	private func migrateFromLegacyPockIfNeeded() {
		let legacyID = "com.pigigaldi.pock"
		let defaults = UserDefaults.standard
		let doneKey = "lumi.didMigrateFromPock"
		guard let id = Bundle.main.bundleIdentifier, id != legacyID, !defaults.bool(forKey: doneKey) else { return }
		if let legacy = defaults.persistentDomain(forName: legacyID) {
			let current = defaults.persistentDomain(forName: id) ?? [:]
			defaults.setPersistentDomain(legacy.merging(current) { _, new in new }, forName: id)
		}
		let fm = FileManager.default
		let legacyWidgets = (kWidgetsPathURL.deletingLastPathComponent().deletingLastPathComponent()
			.appendingPathComponent("Pock/Widgets")).path
		do {
			if !fm.fileExists(atPath: kWidgetsPath), fm.fileExists(atPath: legacyWidgets) {
				try fm.createDirectory(at: kWidgetsPathURL.deletingLastPathComponent(), withIntermediateDirectories: true)
				try fm.copyItem(atPath: legacyWidgets, toPath: kWidgetsPath)
			}
			defaults.set(true, forKey: doneKey)
		} catch {
			NSLog("[Lumi] Widgets migration from Pock failed: \(error.localizedDescription)")
		}
	}

	func applicationDidFinishLaunching(_ aNotification: Notification) {
		/// Set Roger allowed log levels
		#if DEBUG
        Roger.allowedLevels = [.error, .debug, .info]
		#else
		Roger.allowedLevels = []
		#endif

		/// Add main bar menu item
		addMainBarItem()

		/// Register for notifications
		NotificationCenter.default.addObserver(self, selector: #selector(updateMenuItemsAfterLatestVersionsFetch), name: .didFetchLatestVersions, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(screenGlowDidChange(_:)), name: .lumiScreenGlowDidChange, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(hiddenStateDidChange), name: .lumiHiddenStateDidChange, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(claudeAdapterHealthDidChange), name: .claudeDesktopAdapterHealthDidChange, object: nil)
		
		/// Load installed widgets and prepare touch bar
		AppController.shared.reloadWidgets {
			AppController.shared.prepareTouchBar()
		}

		/// Deactivate Pock
		NSApp.deactivate()
		
		/// Show On-Board window, if needed
		if Preferences[.didShowOnBoard] == false {
			openOnBoardController()
		}

	}
	
	/// `lumi://glow?...` (see MarqueeAlerts.handle(url:) and docs/claude-code-hooks.md).
	func application(_ application: NSApplication, open urls: [URL]) {
		urls.forEach(MarqueeAlerts.handle(url:))
	}

	/// Without a Touch Bar the menu bar icon takes the glow's color while it plays.
	@objc private func screenGlowDidChange(_ notification: Notification) {
		mainBarItem.button?.contentTintColor = notification.object as? NSColor
	}

	@objc private func hiddenStateDidChange() {
		updateMainBarIcon()
	}

	private func updateMainBarIcon() {
		let name: NSImage.Name = AppController.shared.isHiddenByUser ? .lumiStatusPaused : .lumiInnerIcon
		let icon = NSImage(named: name) ?? NSImage(named: .lumiInnerIcon)
		icon?.size = NSSize(width: 18, height: 18)
		icon?.isTemplate = true
		mainBarItem.button?.image = icon
	}

	@objc private func claudeAdapterHealthDidChange() {
		claudeSelfCheckMenuItem.setBadge(ClaudeDesktopStatusService.shared.adapterLooksBroken ? "!" : nil)
	}

	@objc private func runClaudeSelfCheck() {
		let alert = NSAlert()
		alert.messageText = "claude-self-check.title".localized
		alert.informativeText = ClaudeDesktopStatusService.shared.selfCheckReport()
		NSApp.activate(ignoringOtherApps: true)
		alert.runModal()
	}

	@objc private func exportPreset() { LumiPreset.runExportPanel() }
	@objc private func importPreset() { LumiPreset.runImportPanel() }

	func applicationWillTerminate(_ notification: Notification) {
		/// Tear down Pock to be sure to reset user defined Touch Bar settings.
		AppController.shared.tearDownTouchBar()
	}

	// MARK: Setup main bar menu items
	private func addMainBarItem() {
		if mainBarItem.button != nil {
			updateMainBarIcon()
			/// Create menu
			setupMainBarMenuItems()
			mainBarItem.menu = mainBarMenu
		}
	}
	
	// MARK: Advanced menu
	private lazy var advancedMenuItem: NSMenuItem = {
		let menu = NSMenu(title: "menu.advanced".localized)
		menu.addItem(NSMenuHeader.new(title: "menu.widgets".localized))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.re-install-default-widgets".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "w"
		))
        menu.addItem(NSMenuItemCustomView.new(
            title: "menu.advanced.open-widgets-folder".localized,
            target: self,
            selector: #selector(selectAdvancedSectionItem(_:)),
            keyEquivalent: "f"
        ))
		menu.addItem(NSMenuHeader.new(title: "general.action.reload".localized))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.reload_pock".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "r"
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.relaunch_pock".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "R",
			isAlternate: true
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.reload_touchbar".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "s"
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.relaunch_touchbar".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "S",
			isAlternate: true
		))
		menu.addItem(NSMenuHeader.new(title: "menu.advanced.presets".localized))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.export-preset".localized,
			target: self,
			selector: #selector(exportPreset),
			keyEquivalent: nil
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.import-preset".localized,
			target: self,
			selector: #selector(importPreset),
			keyEquivalent: nil
		))
        menu.addItem(NSMenuHeader.new(title: "menu.developers".localized))
        menu.addItem(NSMenuItemCustomView.new(
            title: "menu.advanced.show_debug_console".localized,
            target: self,
            selector: #selector(selectAdvancedSectionItem(_:)),
            keyEquivalent: "d"
        ))
		let menuItem = NSMenuItem(title: "menu.advanced".localized, action: nil, keyEquivalent: "")
		menuItem.submenu = menu
		menuItem.view = NSMenuItemCustomView(item: menuItem)
		return menuItem
	}()
	
	// MARK: Debug menu
	#if DEBUG
	private lazy var _debugMenuItem: NSMenuItem = {
		let debugMenu = NSMenu(title: "LumiDebug")
		debugMenu.addItem(NSMenuHeader.new(title: "Widgets"))
		debugMenu.addItem(withTitle: "Reload Widgets", action: #selector(reloadWidgets), keyEquivalent: "")
		debugMenu.addItem(NSMenuHeader.new(title: "General"))
		debugMenu.addItem(withTitle: "Open On-Board…", action: #selector(openOnBoardController), keyEquivalent: "")
		debugMenu.addItem(withTitle: "Toggle Touch Bar visibility", action: #selector(toggleTouchBarVisibility), keyEquivalent: "")
		debugMenu.addItem(withTitle: "Relaunch Lumi", action: #selector(relaunch), keyEquivalent: "")
		let debugMenuItem = NSMenuItem(title: "Debug…", action: nil, keyEquivalent: "")
		debugMenuItem.submenu = debugMenu
		debugMenuItem.view = NSMenuItemCustomView(item: debugMenuItem)
		return debugMenuItem
	}()
	#endif

	// MARK: Main bar menu items
	// swiftlint:disable function_body_length
	private func setupMainBarMenuItems() {
		// MARK: About Pock
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.general".localized, height: 22))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.about".localized,
			target: self,
			selector: #selector(openWebsite),
			keyEquivalent: nil
		))
		
		// MARK: Preferences
		preferencesMenuItem = NSMenuBadgeItemView.item(
			title: "menu.preferences".localized,
			target: self,
			selector: #selector(openPreferences),
			keyEquivalent: ","
		)
		mainBarMenu.addItem(preferencesMenuItem)
		
		// MARK: Widgets
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.widgets".localized))
		manageWidgetsMenuItem = NSMenuBadgeItemView.item(
			title: "menu.widgets.manage-widgets".localized,
			target: self,
			selector: #selector(openWidgetsManager),
			keyEquivalent: "m"
		)
		mainBarMenu.addItem(manageWidgetsMenuItem)
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.widgets.install-widget".localized,
			target: self,
			selector: #selector(openWidgetInstallPanel),
			keyEquivalent: "i"
		))
		
		// MARK: Customize Touch Bar
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.customization".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.customization.pock".localized,
			target: self,
			selector: #selector(openCustomizationPalette),
			keyEquivalent: "p"
		))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.customization.control-strip".localized,
			target: self,
			selector: #selector(openCustomizationPalette),
			keyEquivalent: "c"
		))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.customization.escape-key".localized,
			target: self,
			selector: #selector(openEscapeKeySettings),
			keyEquivalent: "e"
		))

		// MARK: AI Tools
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.ai-tools".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.ai-tools.manage".localized,
			target: self,
			selector: #selector(openWidgetsManager),
			keyEquivalent: nil
		))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.ai-tools.preview-marquee".localized,
			target: self,
			selector: #selector(previewAIMarquee),
			keyEquivalent: nil
		))
		claudeSelfCheckMenuItem = NSMenuBadgeItemView.item(
			title: "menu.ai-tools.claude-self-check".localized,
			target: self,
			selector: #selector(runClaudeSelfCheck),
			keyEquivalent: nil
		)
		mainBarMenu.addItem(claudeSelfCheckMenuItem)
		
		// MARK: Advanced
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.advanced".localized))
		mainBarMenu.addItem(advancedMenuItem)

		#if DEBUG
		// MARK: Debug
		mainBarMenu.addItem(NSMenuHeader.new(title: "Debug"))
		mainBarMenu.addItem(_debugMenuItem)
		#endif
		
		// MARK: Quit Pock
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.goodbye".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.quit".localized,
			target: NSApp,
			selector: #selector(NSApp.terminate(_:)),
			keyEquivalent: "q"
		))
		
		// MARK: Set indentation level for advanced menu
		if #available(macOS 11, *) {
			return
		}
	}
	// swiftlint:enable function_body_length
	
	// MARK: Update menu items for new versions
	@objc private func updateMenuItemsAfterLatestVersionsFetch() {
		guard let latestVersions = Updater.cachedLatestReleases else {
			return
		}
		var coreBadge: Int = 0
        if latestVersions.core.name.isGreatherThan(Updater.fullAppVersion) {
			coreBadge = 1
		}
		var widgetsToUpdate: Int = 0
		for widget in WidgetsLoader.installedWidgets {
            let newVersion = Updater.newVersion(for: widget)
            if newVersion.version != nil || newVersion.error != nil {
				widgetsToUpdate += 1
			}
		}
		async { [weak self, coreBadge, widgetsToUpdate] in
			guard let self = self else {
				return
			}
			self.preferencesMenuItem.setBadge(coreBadge > 0 ? "\(coreBadge)" : nil)
			self.manageWidgetsMenuItem.setBadge(widgetsToUpdate > 0 ? "\(widgetsToUpdate)" : nil)
			if coreBadge + widgetsToUpdate > 0 {
				let base = self.mainBarItem.button
				let badge = NSView(frame: .zero)
				badge.wantsLayer = true
				badge.layer?.backgroundColor = NSColor.systemRed.cgColor
				badge.layer?.cornerRadius = 2
				base?.addSubview(badge)
				badge.height(4)
				badge.width(4)
				badge.rightToSuperview(offset: -3)
				badge.bottomToSuperview(offset: -4)
			} else {
				self.mainBarItem.button?.subviews.forEach({ $0.removeFromSuperview() })
			}
		}
	}

	// MARK: Open website
	@objc private func openWebsite() {
		AppController.shared.openWebsite()
	}
	
	// MARK: Open preferences
	@objc private func openPreferences() {
		AppController.shared.openController(PreferencesViewController())
	}

	// MARK: Open Escape key settings
	@objc private func openEscapeKeySettings() {
		AppController.shared.openController(EscapeKeySettingsViewController())
	}

	@objc private func previewAIMarquee() {
		MarqueeAlerts.previewAll()
	}
	
	// MARK: Open widgets manager
	@objc private func openWidgetsManager() {
		AppController.shared.openController(WidgetsManagerViewController())
	}
	
	// MARK: Open widget install panel
	@objc private func openWidgetInstallPanel() {
		let controller = WidgetsManagerViewController()
		AppController.shared.openController(controller)
		controller.presentWidgetInstallPanel(withInitialState: .dragdrop)
	}
	
	// MARK: Open customization menu
	@objc private func openCustomizationPalette(_ sender: NSMenuItem) {
		switch sender.keyEquivalent {
		case "p":
			AppController.shared.openLumiCustomizationPalette()
		case "c":
			AppController.shared.openControlStripCustomizationPalette()
		default:
			return
		}
	}
	
	// MARK: Select advanced section item
	@objc private func selectAdvancedSectionItem(_ sender: NSMenuItem) {
        switch sender.keyEquivalent {
        case "w":
			AppController.shared.reInstallDefaultWidgets()
        case "f":
            NSWorkspace.shared.open(kWidgetsPathURL)
        case "r":
            AppController.shared.reload(shouldFetchLatestVersions: true)
        case "R":
            AppController.shared.relaunch()
        case "s":
            TouchBarHelper.reloadTouchBarAgent()
        case "S":
            TouchBarHelper.reloadTouchBarServer { _ in
                NSApp.activate(ignoringOtherApps: true)
            }
        case "d":
            AppController.shared.showDebugConsole()
        default:
            return
        }
	}
	
	// MARK: Open On-Board window
	@objc private func openOnBoardController() {
		AppController.shared.openController(OnBoardViewController())
	}
    
    // MARK: Show debug console
    @objc private func showDebugConsole() {
        AppController.shared.showDebugConsole()
    }

}

#if DEBUG
private extension AppDelegate {
	// MARK: Toggle Touch Bar visibility
	@objc private func toggleTouchBarVisibility() {
		AppController.shared.toggleVisibility()
	}
	// MARK: Reload Widgets
	@objc private func reloadWidgets() {
		AppController.shared.reloadWidgets {}
	}
	// MARK: Relaunch Pock
	@objc private func relaunch() {
		AppController.shared.relaunch()
	}
}
#endif
