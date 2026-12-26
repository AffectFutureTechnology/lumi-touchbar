//
//  LumiTouchBarController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import ApplicationServices
import PockKit

/// Customization identifier
extension NSTouchBar.CustomizationIdentifier {
	static let lumiTouchBarController = "LumiTouchBarController"
}

extension NSTouchBarItem.Identifier {
	static let lumiEscape = NSTouchBarItem.Identifier("io.github.affectfuturetechnology.lumi.escape")
}

/// Pock (main Touch Bar controller)
internal class LumiTouchBarController: PKTouchBarMouseController {

	/// Data
	private(set) var widgets: [NSTouchBarItem.Identifier: PKWidgetInfo] = [:]
	private(set) var cachedItems: [NSTouchBarItem.Identifier: NSTouchBarItem] = [:]
	
	private var currentItems: [NSTouchBarItem.Identifier] {
		return touchBar?.itemIdentifiers ?? []
	}
	private var emptyTouchBarController: EmptyTouchBarController?

	/// Custom ESC key state
	private var escapeKey: EscapeKeyItem?
	private var lastFrontmostBundleIdentifier: String?
	private var isObservingEscapeNotifications: Bool = false

	/// AI contextual overlay & completion marquee state
	private var activeAIOverlayController: AIOverlayTouchBarController?
	private var activeAIOverlayBundleId: String?
	private var activeAIOverlayModuleId: String?
	private var isAIOverlayTemporarilyDismissed: Bool = false
	private var completionWatcher: AntigravityQuotaService?
	
	internal var allowedCustomizationIdentifiers: [NSTouchBarItem.Identifier] {
		var identifiers = Array(widgets.keys) + [.flexibleSpace]
		if !identifiers.contains(.lumiEscape) {
			identifiers.insert(.lumiEscape, at: 0)
		}
		return identifiers
	}
	
	// MARK: Mouse Support
	private var touchBarView: NSView? {
		guard let views = NSFunctionRow._topLevelViews() as? [NSView], let view = views.last else {
            Roger.debug("Touch Bar is not available.")
            return nil
		}
		return view
	}
	public override var parentView: NSView? {
		get {
			return touchBarView
		} set {
			super.parentView = newValue
		}
	}
	
	// MARK: Overrides
	override func didLoad() {
		super.didLoad()
		registerEscapeObserversIfNeeded()
		Roger.debug("[LumiTouchBarController] Loaded.")
	}
	
	deinit {
		Roger.info("Deinit")
		unregisterEscapeObservers()
		flushWidgetItems()
		emptyTouchBarController = nil
		touchBar = nil
	}

	private func registerEscapeObserversIfNeeded() {
		guard !isObservingEscapeNotifications else { return }
		isObservingEscapeNotifications = true
		if let frontId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
		   frontId != Bundle.main.bundleIdentifier {
			lastFrontmostBundleIdentifier = frontId
		}
		NSWorkspace.shared.notificationCenter.addObserver(
			self,
			selector: #selector(activeApplicationDidChange(_:)),
			name: NSWorkspace.didActivateApplicationNotification,
			object: nil
		)
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(escapeKeySettingsDidChange),
			name: .didChangeEscapeKeySettings,
			object: nil
		)
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(antigravityQuotaSettingsDidChange),
			name: .didChangeAIModuleSettings,
			object: nil
		)
		updateCompletionWatcher()
	}

	private func unregisterEscapeObservers() {
		guard isObservingEscapeNotifications else { return }
		isObservingEscapeNotifications = false
		NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
		NotificationCenter.default.removeObserver(self, name: .didChangeEscapeKeySettings, object: nil)
		NotificationCenter.default.removeObserver(self, name: .didChangeAIModuleSettings, object: nil)
		completionWatcher?.stop()
		completionWatcher = nil
	}

	/// The completion watcher only runs while the marquee is enabled.
	private func updateCompletionWatcher() {
		DockBadgeWatcher.shared.sync()
		guard AIModuleRegistry.shared.completionMarquee.isEnabled else {
			completionWatcher?.stop()
			completionWatcher = nil
			return
		}
		guard completionWatcher == nil else { return }
		let watcher = AntigravityQuotaService()
		watcher.onGenerationCompleted = {
			MarqueeAlerts.fire(.antigravity)
		}
		watcher.start(enableTickTimer: false)
		completionWatcher = watcher
	}

	@objc private func activeApplicationDidChange(_ notification: Notification) {
		guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
			  let bundleId = app.bundleIdentifier else {
			return
		}
		// Keep previous app's state when focusing Pock's own settings windows
		if bundleId == Bundle.main.bundleIdentifier {
			return
		}
		let previous = lastFrontmostBundleIdentifier
		lastFrontmostBundleIdentifier = bundleId
		if previous != bundleId {
			isAIOverlayTemporarilyDismissed = false
		}
		updateEscapeKeyAppearance()
		syncAntigravityQuotaPanel()
	}

	@objc private func escapeKeySettingsDidChange() {
		ensureEscapeItemInCurrentItemsIfNeeded()
		let mode: EscapeKeyMode = Preferences[.escapeKeyMode]
		if mode != .never && cachedItems[.lumiEscape] == nil {
			AppController.shared.reload(shouldFetchLatestVersions: false)
			return
		}
		updateEscapeKeyAppearance()
	}

	@objc private func antigravityQuotaSettingsDidChange() {
		// The esc component may have been switched on/off in the widgets manager.
		escapeKeySettingsDidChange()
		updateCompletionWatcher()
		isAIOverlayTemporarilyDismissed = false
		syncAntigravityQuotaPanel()
	}

	internal func syncAntigravityQuotaPanel() {
		guard !isAIOverlayTemporarilyDismissed,
			  !AppController.shared.isHiddenByUser,
			  !AppController.shared.isLocked,
			  let nav = AppController.shared.navigationController else {
			dismissAntigravityQuotaPanel()
			return
		}

		let bundleId = lastFrontmostBundleIdentifier
		let registry = AIModuleRegistry.shared
		if registry.claudeDesktop.isEnabled
			|| (registry.completionMarquee.isEnabled && registry.claudeDesktop.setting("completionMarquee")) {
			// Watches Claude Desktop in the background too, for the completion marquee.
			ClaudeDesktopStatusService.shared.startIfNeeded()
		}
		if registry.workbuddyCN.isEnabled
			|| (registry.completionMarquee.isEnabled && registry.workbuddyCN.setting("completionMarquee")) {
			WorkBuddyStatusService.domestic.startIfNeeded()
		}
		if registry.workbuddyIntl.isEnabled
			|| (registry.completionMarquee.isEnabled && registry.workbuddyIntl.setting("completionMarquee")) {
			WorkBuddyStatusService.international.startIfNeeded()
		}
		guard let activeId = bundleId, let module = registry.overlayModule(for: activeId) else {
			dismissAntigravityQuotaPanel()
			return
		}
		if let existing = activeAIOverlayController,
		   activeAIOverlayModuleId == module.id,
		   activeAIOverlayBundleId == activeId {
			existing.reassertOnTop()
			return
		}
		dismissAntigravityQuotaPanel()
		guard let controller = module.makeOverlay(for: activeId) else { return }
		controller.activeBundleIdentifier = activeId
		controller.onRequestBackToDock = { [weak self] in
			self?.temporarilyDismissAntigravityQuotaPanel()
		}
		activeAIOverlayController = controller
		activeAIOverlayBundleId = activeId
		activeAIOverlayModuleId = module.id
		nav.push(controller)
	}

	/// Double-ctrl while an app with its own AI bar (Claude, Antigravity, ...) is in front:
	/// switches between that bar and the Dock bar instead of hiding Lumi altogether.
	/// Returns false when the frontmost app has no AI bar, so the shortcut keeps its old meaning.
	internal func toggleAIOverlayFromShortcut() -> Bool {
		guard !AppController.shared.isLocked,
			  AIModuleRegistry.shared.overlayModule(for: lastFrontmostBundleIdentifier) != nil else {
			return false
		}
		if activeAIOverlayController != nil {
			temporarilyDismissAntigravityQuotaPanel()
			return true
		}
		if isAIOverlayTemporarilyDismissed {
			isAIOverlayTemporarilyDismissed = false
			syncAntigravityQuotaPanel()
			return true
		}
		return false
	}

	private func temporarilyDismissAntigravityQuotaPanel() {
		isAIOverlayTemporarilyDismissed = true
		dismissAntigravityQuotaPanel()
	}

	internal func dismissAntigravityQuotaPanel() {
		guard let controller = activeAIOverlayController else { return }
		activeAIOverlayController = nil
		activeAIOverlayBundleId = nil
		activeAIOverlayModuleId = nil
		if AppController.shared.navigationController?.visibleController === controller {
			AppController.shared.navigationController?.popLastController()
		} else {
			controller.dismiss()
		}
	}

	private func updateEscapeKeyAppearance() {
		escapeKey?.update(for: lastFrontmostBundleIdentifier)
	}

	override func present() {
        guard AppController.shared.isLocked == false, isVisible == false else {
			return
		}
		for widget in WidgetsLoader.loadedWidgets {
			widgets[NSTouchBarItem.Identifier(widget.bundleIdentifier)] = widget
		}
		ensureEscapeItemInCurrentItemsIfNeeded()
		let placement: Int64
		let presentationMode: PresentationMode
		switch Preferences[.layoutStyle] as LayoutStyle {
		case .withControlStrip:
			placement = 0
			presentationMode = .appWithControlStrip
		case .fullWidth:
			placement = 1
			presentationMode = .app
		}
		isVisible = true
		if #available (macOS 10.14, *) {
			NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		} else {
			NSTouchBar.presentSystemModalFunctionBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		}
		TouchBarHelper.setPresentationMode(to: presentationMode)
		checkForBlankTouchBar()
		async(after: 0.15) { [weak self] in
			self?.syncAntigravityQuotaPanel()
		}
	}
	
	override func minimize() {
		emptyTouchBarController?.dismiss()
		super.minimize()
	}
	
	override func dismiss() {
		dismissAntigravityQuotaPanel()
		emptyTouchBarController?.dismiss()
		guard isVisible else {
			return
		}
		TouchBarHelper.setPresentationMode(to: Preferences[.userDefinedPresentationMode] as PresentationMode)
		super.dismiss()
	}
	
	private func flushWidgetItems() {
		cachedItems.removeAll()
		widgets.removeAll()
	}

	/// Ensure custom Esc item is at the far left when ESC mode is not `.never`.
	private func ensureEscapeItemInCurrentItemsIfNeeded() {
		let mode: EscapeKeyMode = Preferences[.escapeKeyMode]
		let configKey = "NSTouchBarConfig: \(NSTouchBar.CustomizationIdentifier.lumiTouchBarController)"
		var config = (UserDefaults.standard.dictionary(forKey: configKey)) ?? [:]
		var items = (config["CurrentItems"] as? [String]) ?? []
		let escapeId = NSTouchBarItem.Identifier.lumiEscape.rawValue
		if mode == .never {
			if items.contains(escapeId) {
				items.removeAll { $0 == escapeId }
				config["CurrentItems"] = items
				UserDefaults.standard.set(config, forKey: configKey)
			}
		} else if !items.contains(escapeId) {
			items.insert(escapeId, at: 0)
			config["CurrentItems"] = items
			UserDefaults.standard.set(config, forKey: configKey)
		}
	}

	/// Setup Touch Bar
	override func makeTouchBar() -> NSTouchBar? {
		let touchBar = NSTouchBar()
		touchBar.delegate = self
		touchBar.customizationIdentifier = .lumiTouchBarController
		touchBar.customizationAllowedItemIdentifiers = allowedCustomizationIdentifiers
		for key in widgets.keys {
			Roger.info("[\(key.rawValue)] - Allowed for customization")
		}
		return touchBar
	}

	/// Make Touch Bar item for given identifier
	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		if let item = cachedItems[identifier] {
			Roger.info("[\(identifier.rawValue)][item] - cached")
			return item
		}
		if identifier == .lumiEscape {
			let escape = EscapeKeyItem(identifier: .lumiEscape)
			escape.update(for: lastFrontmostBundleIdentifier)
			escapeKey = escape
			cachedItems[identifier] = escape.item
			return escape.item
		}
		guard let widget = widgets[identifier] else {
			Roger.error("Can't find `NSTouchBarItem` for given identifier: `\(identifier)`")
			return nil
		}
		Roger.info("[\(identifier.rawValue)][item] - initializes")
		let item = PKWidgetTouchBarItem(widget: widget)
		cachedItems[identifier] = item
		return item
	}

	// MARK: Blank Touch Bar
	private func checkForBlankTouchBar() {
		emptyTouchBarController?.dismiss()
		emptyTouchBarController = nil
		guard Preferences[.allowBlankTouchBar] == false else {
			return
		}
		async(after: 0.225) { [weak self] in
			guard let self = self else {
				return
			}
			if self.widgets.isEmpty {
				self.emptyTouchBarController = AppController.shared.showEmptyTouchBarController(with: .installDefault)
			} else {
				if self.currentItems.isEmpty {
					self.emptyTouchBarController = AppController.shared.showEmptyTouchBarController(with: .empty)
				}
			}
		}
	}
	
	// MARK: Mouse delegates
	
	private var mouseDelegates: [PKScreenEdgeMouseDelegate] {
		return cachedItems.values.compactMap({ ($0 as? PKWidgetTouchBarItem)?.widget as? PKScreenEdgeMouseDelegate })
	}
	
	// MARK: Mouse Overrides
	override func reloadScreenEdgeController() {
		if Preferences[.mouseSupportEnabled], let parentView = parentView {
			let color: NSColor = Preferences[.showTrackingArea] ? .systemBlue : .clear
			self.edgeController = PKScreenEdgeController(mouseDelegate: self, parentView: parentView, barColor: color)
		} else {
			self.edgeController?.tearDown(invalidate: true)
			self.edgeController = nil
		}
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseEnteredAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseEnteredAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseEnteredAtLocation: location, in: view)
		})
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseMovedAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseMovedAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseMovedAtLocation: location, in: view)
		})
	}
    
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseScrollWithDelta delta: CGFloat, atLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseScrollWithDelta: delta, atLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController?(controller, mouseScrollWithDelta: delta, atLocation: location, in: view)
		})
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseClickAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseClickAtLocation: location, in: view)
		})
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, mouseExitedAtLocation location: NSPoint, in view: NSView) {
		super.screenEdgeController(controller, mouseExitedAtLocation: location, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController(controller, mouseExitedAtLocation: location, in: view)
		})
	}
	
	// MARK: Dragging Overrides
	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingEntered info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
		var returnable: NSDragOperation?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, draggingEntered: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			self.showDraggingInfo(info, filepath: filepath)
			break
		}
		return returnable ?? super.screenEdgeController(controller, draggingEntered: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingUpdated info: NSDraggingInfo, filepath: String, in view: NSView) -> NSDragOperation {
		var returnable: NSDragOperation?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, draggingUpdated: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			self.updateCursorLocation(info.draggingLocation)
			self.updateDraggingInfoLocation(info.draggingLocation)
			break
		}
		return returnable ?? super.screenEdgeController(controller, draggingUpdated: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, performDragOperation info: NSDraggingInfo, filepath: String, in view: NSView) -> Bool {
		var returnable: Bool?
		for delegate in mouseDelegates {
			guard let operation = delegate.screenEdgeController?(controller, performDragOperation: info, filepath: filepath, in: view) else {
				continue
			}
			returnable = operation
			break
		}
		return returnable ?? super.screenEdgeController(controller, performDragOperation: info, filepath: filepath, in: view)
	}
	
	override func screenEdgeController(_ controller: PKScreenEdgeController, draggingEnded info: NSDraggingInfo, in view: NSView) {
		super.screenEdgeController(controller, draggingEnded: info, in: view)
		mouseDelegates.forEach({
			$0.screenEdgeController?(controller, draggingEnded: info, in: view)
		})
	}

}
