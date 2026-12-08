//
//  AppController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import Combine
import Magnet
import PockKit

internal extension Notification.Name {
	static let lumiHiddenStateDidChange = Notification.Name("io.github.affectfuturetechnology.lumi.hiddenStateDidChange")
}

internal struct MessageAction {
	internal enum Key: String {
		case none = "", esc = "\u{1b}", enter = "\r"
	}
	typealias MessageActionHandler = () -> Void
	let title: String
	let key: Key
	let action: MessageActionHandler?
	internal init(title: String, key: Key = .none, action: MessageActionHandler? = nil) {
		self.title = title
		self.key = key
		self.action = action
	}
}

// swiftlint:disable file_length
internal class AppController: NSResponder {
	
	/// Singleton
	static let shared = AppController()

	/// Double `ctrl` hotkey
	private var doubleCtrlHotKey: HotKey?
	
	/// Once (upon) a day timer
	
	/// Current window controller
	private var windowController: NSWindowController?
    
    /// Debug console controller
    private var debugConsoleController: NSWindowController?

	/// Private initialiser
	private override init() {
		super.init()
        if Preferences[.showDebugConsoleOnLaunch] {
            showDebugConsole()
        }
		if Preferences[.userDefinedPresentationMode] as PresentationMode == .undefined {
			Preferences[.userDefinedPresentationMode] = TouchBarHelper.currentPresentationMode.rawValue
		}
		TouchBarHelper.swizzleFunctions()
		registerForInternalNotifications()
		registerDoubleControlHotKey()
		clearTemporaryWidgetsFolder()
        startListeningForScreenLockNotifications()
        // Show fake badge for testing
        #if DEBUG
        NSApp.dockTile.badgeLabel = "stage"
        #else
        NSApp.dockTile.badgeLabel = nil
        #endif
	}
	
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	/// Core
	private(set) var navigationController: PKTouchBarNavigationController!
	private(set) var lumiTouchBarController: LumiTouchBarController!

	internal var isVisible: Bool {
		return navigationController?.visibleController?.isVisible == true
	}
    
    internal private(set) var isLocked: Bool = false
    internal private(set) var isHiddenByUser: Bool = false {
        didSet {
            guard oldValue != isHiddenByUser else { return }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .lumiHiddenStateDidChange, object: self.isHiddenByUser)
            }
        }
    }
    
    /// Listen for lock notifications
    private lazy var disposeBag = Set<AnyCancellable>()
    private func startListeningForScreenLockNotifications() {
        let notificationCenter = DistributedNotificationCenter.default()
        // listen for `screen is locked`
        notificationCenter.publisher(for: .init("com.apple.screenIsLocked")).sink { [weak self] _ in
            Roger.debug("Screen is locked. Tearing down LumiTouchBarController...")
            self?.isLocked = true
            TouchBarHelper.markTouchBarAsDimmed(true)
        }.store(in: &disposeBag)
        // listen for `screen is unlocked`
        notificationCenter.publisher(for: .init("com.apple.screenIsUnlocked")).sink { [weak self] _ in
            self?.isLocked = false
            if self?.isHiddenByUser == false, self?.lumiTouchBarController?.isVisible != true {
                Roger.debug("Screen is unlocked. Preparing LumiTouchBarController...")
                TouchBarHelper.markTouchBarAsDimmed(false)
            } else {
                Roger.debug("Screen is unlocked. Skipping restore (hiddenByUser=\(self?.isHiddenByUser ?? false)).")
            }
        }.store(in: &disposeBag)
    }
	
	/// Clear tmp widgets folder
	private func clearTemporaryWidgetsFolder() {
		WidgetsInstaller().clearTemporaryWidgetsFolder()
	}
	
	/// Fetch latest versions
	///
	/// Custom "Touch Bar" fork: update checks against pock.app are disabled. Checking would offer the
	/// official Pock build, which shares this bundle identifier and would replace the customised app.
	/// Kept as a no-op so existing callers (reload, widgets manager) keep working without network access.
	internal func fetchLatestVersions(_ completion: @escaping () -> Void) {
		async { [completion] in
			completion()
		}
	}
	
	/// Open Website
	internal func openWebsite(_ customURL: URL? = nil) {
		guard let url = customURL ?? URL(string: "base.website_url".localized) else {
			return
		}
		NSWorkspace.shared.open(url)
	}
	
	/// Setup
	internal func prepareTouchBar() {
		guard isHiddenByUser == false, isLocked == false else {
			return
		}
		if let controller = lumiTouchBarController {
			if !controller.isVisible {
				controller.present()
			}
			return
		}
		lumiTouchBarController = LumiTouchBarController.load()
		navigationController = PKTouchBarNavigationController(rootController: lumiTouchBarController)
	}

	/// Dismiss
	internal func tearDownTouchBar() {
		navigationController?.dismiss()
		lumiTouchBarController = nil
		navigationController = nil
	}

	/// Reload
	@objc internal func reload(shouldFetchLatestVersions: Bool) {
		func _reload() {
			isHiddenByUser = false
			tearDownTouchBar()
			dsleep(0.1)
			prepareTouchBar()
		}
		if shouldFetchLatestVersions {
			reloadWidgets { [weak self] in
				self?.fetchLatestVersions {
					_reload()
				}
			}
		} else {
			_reload()
		}
	}
	
	/// Re-install defaults widgets
	@objc internal func reInstallDefaultWidgets() {
		let controller = WidgetsManagerViewController()
		openController(controller)
		controller.presentWidgetInstallPanel(withInitialState: .installDefault)
	}
	
	/// Reload (widgets)
	@objc internal func reloadWidgets(_ completion: @escaping () -> Void) {
		WidgetsLoader().loadInstalledWidgets { [completion] _ in
			completion()
		}
	}
	
	/// Relaunch
	@objc internal func relaunch() {
		guard let relaunchPpath = Bundle.main.path(forResource: "Relaunch", ofType: nil) else {
			return
		}
		let task = Process()
		task.launchPath = relaunchPpath
		task.arguments  = ["\(ProcessInfo.processInfo.processIdentifier)"]
		task.launch()
	}

	/// Toggle
	/// Double-ctrl: in apps with an AI bar it flips between that bar and the Dock bar;
	/// elsewhere it hides / shows Lumi as before.
	@objc private func didPressDoubleControl() {
		if !isHiddenByUser, lumiTouchBarController?.toggleAIOverlayFromShortcut() == true {
			return
		}
		toggleVisibility()
	}

	@objc internal func toggleVisibility() {
		if isVisible {
			isHiddenByUser = true
			navigationController?.minimize()
			TouchBarHelper.setPresentationMode(to: Preferences[.userDefinedPresentationMode] as PresentationMode)
		} else {
			isHiddenByUser = false
			if lumiTouchBarController == nil {
				prepareTouchBar()
			} else {
				navigationController?.deminimize()
				lumiTouchBarController?.syncAntigravityQuotaPanel()
			}
		}
	}
	
	/// Blank Touch Bar
	internal func showEmptyTouchBarController(with state: EmptyTouchBarController.State) -> EmptyTouchBarController {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		controller.state = state
		controller.pushOnMainNavigationController()
		return controller
	}
	
	/// Register for internal notifications
	private func registerForInternalNotifications() {
		NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .shouldReloadLumi, object: nil)
	}

	/// Register double `ctrl` hotkey
	private func registerDoubleControlHotKey() {
		doubleCtrlHotKey = HotKey(key: .control, double: true, target: self, selector: #selector(didPressDoubleControl))
	}
	
	// MARK: Show messages panel to inform users about certain situations
	internal func showMessagePanelWith(
		error: Error? = nil,
		title: String? = nil,
		message: String? = nil,
		style: NSAlert.Style = .informational,
		actions: [MessageAction] = []
	) {
		precondition(actions.count <= 4, "Invalid alert actions count. `NSAlert` can only have a maximum of 3 buttons other than `cancel`")
		precondition(actions.filter({ $0.key == .esc }).count <= 1, "Invalid number of `cancel` actions. Only one is allowed.")
		let alert = NSAlert()
		alert.messageText = title ?? "alert.title.default".localized
		alert.informativeText = message ?? "alert.message.default".localized
		alert.alertStyle = style
        var actionsList = actions
		if actionsList.isEmpty {
			let cancel = alert.addButton(withTitle: "general.action.cancel".localized)
			cancel.keyEquivalent = MessageAction.Key.esc.rawValue
            actionsList = [MessageAction(title: cancel.title)]
		} else {
            actionsList.forEach({
				let button = alert.addButton(withTitle: $0.title)
				button.keyEquivalent = $0.key.rawValue
			})
		}
		NSApp.activate(ignoringOtherApps: true)
		defer {
			NSApp.deactivate()
		}
		switch alert.runModal() {
		case .alertFirstButtonReturn:
            actionsList[0].action?()
		case .alertSecondButtonReturn:
            actionsList[1].action?()
		case .alertThirdButtonReturn:
            actionsList[2].action?()
		default:
			return
		}
	}
	
	// MARK: Open controller
	internal func openController(_ controller: NSViewController) {
		windowController?.close()
		let window = NSWindow(contentViewController: controller)
		window.delegate = self
		window.title = controller.title ?? ""
		window.miniwindowTitle = controller.title
		window.titleVisibility = .visible
		window.isReleasedWhenClosed = true
		window.styleMask.remove(.resizable)
		windowController = NSWindowController(window: window)
		windowController?.showWindow(self)
	}

}

extension AppController: NSWindowDelegate {
	func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else {
            return
        }
        switch window.contentViewController {
        case is DebugConsoleViewController:
            debugConsoleController = nil
        default:
            windowController = nil
        }
	}
}

// MARK: Customization menu
extension AppController: NSTouchBarDelegate {
	
	/// Open customization menu
	@objc internal func openLumiCustomizationPalette() {
		if lumiTouchBarController == nil {
			return
		}
		lumiTouchBarController.dismissAntigravityQuotaPanel()
		lumiTouchBarController.minimize()
		NSApp.touchBar = makeTouchBar()
		addCustomizationObservers()
		async(after: 0.375) {
			NSApp.toggleTouchBarCustomizationPalette(self)
		}
	}
	
	@objc internal func openControlStripCustomizationPalette() {
        NSApp.toggleTouchBarControlStripCustomizationPalette(nil)
	}
	
	override func makeTouchBar() -> NSTouchBar? {
		guard let controller = lumiTouchBarController else {
			return nil
		}
		let touchBar = NSTouchBar()
		touchBar.delegate = self
		touchBar.customizationIdentifier = .lumiTouchBarController
		touchBar.customizationAllowedItemIdentifiers = controller.allowedCustomizationIdentifiers
		return touchBar
	}
	
	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		guard let item = lumiTouchBarController.touchBar?.item(forIdentifier: identifier) else {
			Roger.error("Can't find `NSTouchBarItem` for given identifier: `\(identifier)`")
			return nil
		}
		guard let widget = item as? PKWidgetTouchBarItem else {
			return item
		}
		let widgetItem = NSCustomTouchBarItem(identifier: identifier)
		widgetItem.view = widget.viewForCustomizationPalette()
		widgetItem.customizationLabel = widget.customizationLabel
		return widgetItem
	}
	
	private func addCustomizationObservers() {
		NotificationCenter.default.addObserver(self,
											   selector: #selector(didExitCustomization(_:)),
											   name: NSNotification.Name("NSTouchBarDidExitCustomization"),
											   object: nil)
	}
	
	private func removeCustomizationObservers() {
		NotificationCenter.default.removeObserver(self,
												  name: NSNotification.Name("NSTouchBarDidExitCustomization"),
												  object: nil)
	}
	
	@objc private func didExitCustomization(_ sender: Any?) {
		NSApp.touchBar = nil
		lumiTouchBarController.present()
	}
	
}

// MARK: Debug console
extension AppController {
    internal func showDebugConsole() {
        let windowController: NSWindowController
        let window: NSWindow
        if let current = debugConsoleController, let currentWindow = current.window {
            windowController = current
            window = currentWindow
        } else {
            let controller = DebugConsoleViewController()
            window = NSWindow(contentViewController: controller)
            window.title = controller.title ?? ""
            window.miniwindowTitle = controller.title
            window.titleVisibility = .visible
            window.isReleasedWhenClosed = true
            window.level = .normal
            windowController = NSWindowController(window: window)
            debugConsoleController = windowController
        }
        windowController.showWindow(self)
        window.delegate = self
        window.orderFrontRegardless()
    }
}
// swiftlint:enable file_length
