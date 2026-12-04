//
//  PockTouchBarController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import ApplicationServices
import PockKit

/// Customization identifier
extension NSTouchBar.CustomizationIdentifier {
	static let pockTouchBarController = "PockTouchBarController"
}

extension NSTouchBarItem.Identifier {
	static let pockEscape = NSTouchBarItem.Identifier("com.pigigaldi.pock.escape")
}

/// Pock (main Touch Bar controller)
internal class PockTouchBarController: PKTouchBarMouseController {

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
	private var isAIOverlayTemporarilyDismissed: Bool = false
	private var completionWatcher: AntigravityQuotaService?
	
	internal var allowedCustomizationIdentifiers: [NSTouchBarItem.Identifier] {
		var identifiers = Array(widgets.keys) + [.flexibleSpace]
		if !identifiers.contains(.pockEscape) {
			identifiers.insert(.pockEscape, at: 0)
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
		Roger.debug("[PockTouchBarController] Loaded.")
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
			name: .didChangeAntigravityQuotaSettings,
			object: nil
		)
		updateCompletionWatcher()
	}

	private func unregisterEscapeObservers() {
		guard isObservingEscapeNotifications else { return }
		isObservingEscapeNotifications = false
		NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
		NotificationCenter.default.removeObserver(self, name: .didChangeEscapeKeySettings, object: nil)
		NotificationCenter.default.removeObserver(self, name: .didChangeAntigravityQuotaSettings, object: nil)
		completionWatcher?.stop()
		completionWatcher = nil
	}

	/// The completion watcher only runs while the marquee is enabled.
	private func updateCompletionWatcher() {
		guard Preferences[.aiCompletionMarqueeEnabled] as Bool else {
			completionWatcher?.stop()
			completionWatcher = nil
			return
		}
		guard completionWatcher == nil else { return }
		let watcher = AntigravityQuotaService()
		watcher.onGenerationCompleted = {
			guard Preferences[.aiCompletionMarqueeEnabled],
				  !AppController.shared.isLocked,
				  !AppController.shared.isHiddenByUser else {
				return
			}
			RainbowMarqueeEdgeOverlay.shared.trigger(duration: 6.0)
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
		if mode != .never && cachedItems[.pockEscape] == nil {
			AppController.shared.reload(shouldFetchLatestVersions: false)
			return
		}
		updateEscapeKeyAppearance()
	}

	@objc private func antigravityQuotaSettingsDidChange() {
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
		let quickBarsEnabled: Bool = Preferences[.aiQuickBarsEnabled]
		if quickBarsEnabled || (Preferences[.aiCompletionMarqueeEnabled] as Bool) {
			// Watches Claude Desktop in the background too, for the completion marquee.
			ClaudeDesktopStatusService.shared.startIfNeeded()
		}
		let wantsClaudeDesktop = quickBarsEnabled && ClaudeDesktopTouchBarController.handles(bundleId)
		let wantsAntigravity = (Preferences[.antigravityQuotaEnabled] as Bool)
			&& AntigravityQuotaService.isAntigravityBundleIdentifier(bundleId)
		let quickProfile = (Preferences[.aiQuickBarsEnabled] as Bool)
			? AIAppProfile.profile(for: bundleId)
			: nil

		// Determine desired overlay target
		let desiredType: AIOverlayTouchBarController.Type?
		if wantsAntigravity {
			desiredType = AntigravityQuotaTouchBarController.self
		} else if wantsClaudeDesktop {
			desiredType = ClaudeDesktopTouchBarController.self
		} else if quickProfile != nil {
			desiredType = AIQuickBarTouchBarController.self
		} else {
			desiredType = nil
		}
		guard let overlayType = desiredType, let activeId = bundleId else {
			dismissAntigravityQuotaPanel()
			return
		}
		if let existing = activeAIOverlayController,
		   type(of: existing) == overlayType,
		   activeAIOverlayBundleId == activeId {
			existing.reassertOnTop()
			return
		}
		dismissAntigravityQuotaPanel()
		let controller: AIOverlayTouchBarController
		if overlayType == AntigravityQuotaTouchBarController.self {
			let quotaPanel: AntigravityQuotaTouchBarController = AntigravityQuotaTouchBarController.load()
			controller = quotaPanel
		} else if overlayType == ClaudeDesktopTouchBarController.self {
			let claudePanel: ClaudeDesktopTouchBarController = ClaudeDesktopTouchBarController.load()
			controller = claudePanel
		} else {
			let quickBar: AIQuickBarTouchBarController = AIQuickBarTouchBarController.load()
			if let profile = quickProfile {
				quickBar.profile = profile
			}
			controller = quickBar
		}
		controller.activeBundleIdentifier = activeId
		controller.onRequestBackToDock = { [weak self] in
			self?.temporarilyDismissAntigravityQuotaPanel()
		}
		activeAIOverlayController = controller
		activeAIOverlayBundleId = activeId
		nav.push(controller)
	}

	private func temporarilyDismissAntigravityQuotaPanel() {
		isAIOverlayTemporarilyDismissed = true
		dismissAntigravityQuotaPanel()
	}

	internal func dismissAntigravityQuotaPanel() {
		guard let controller = activeAIOverlayController else { return }
		activeAIOverlayController = nil
		activeAIOverlayBundleId = nil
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
		let configKey = "NSTouchBarConfig: \(NSTouchBar.CustomizationIdentifier.pockTouchBarController)"
		var config = (UserDefaults.standard.dictionary(forKey: configKey)) ?? [:]
		var items = (config["CurrentItems"] as? [String]) ?? []
		let escapeId = NSTouchBarItem.Identifier.pockEscape.rawValue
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
		touchBar.customizationIdentifier = .pockTouchBarController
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
		if identifier == .pockEscape {
			let escape = EscapeKeyItem(identifier: .pockEscape)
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
