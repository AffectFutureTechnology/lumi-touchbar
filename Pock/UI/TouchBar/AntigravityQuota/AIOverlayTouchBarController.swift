//
//  AIOverlayTouchBarController.swift
//  Pock
//

import Cocoa
import ApplicationServices
import PockKit

/// Shared helpers for the custom `esc` key used by the main Pock bar and every AI overlay bar.
internal final class EscapeKeyItem: NSObject {

	let item: NSCustomTouchBarItem
	private let container: NSView
	private let button: NSButton
	private let widthConstraint: NSLayoutConstraint

	init(identifier: NSTouchBarItem.Identifier) {
		item = NSCustomTouchBarItem(identifier: identifier)
		item.customizationLabel = "Esc"
		container = NSView(frame: .zero)
		container.translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = container.widthAnchor.constraint(equalToConstant: CGFloat(Preferences[.escapeKeyWidth] as Double))
		widthConstraint.isActive = true
		container.heightAnchor.constraint(equalToConstant: 30).isActive = true
		button = NSButton(title: "esc", target: nil, action: nil)
		button.translatesAutoresizingMaskIntoConstraints = false
		super.init()
		button.target = self
		button.action = #selector(didTap)
		item.view = container
	}

	/// Shows or hides the key according to the per-app ESC rules.
	func update(for bundleIdentifier: String?) {
		let shouldShow = Preferences.shouldShowEscapeKey(for: bundleIdentifier)
		if shouldShow {
			if button.superview !== container {
				container.addSubview(button)
				NSLayoutConstraint.activate([
					button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
					button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
					button.topAnchor.constraint(equalTo: container.topAnchor),
					button.bottomAnchor.constraint(equalTo: container.bottomAnchor)
				])
			}
			button.isHidden = false
			widthConstraint.constant = CGFloat(Preferences[.escapeKeyWidth] as Double)
		} else {
			button.removeFromSuperview()
			widthConstraint.constant = 0
		}
		container.needsLayout = true
		container.superview?.needsLayout = true
	}

	@objc private func didTap() {
		KeyStroke.send(keyCode: 0x35, flags: [])
	}
}

/// Posts synthetic key strokes. Requires Accessibility permission; never prompts on its own
/// (the prompt lives in the Escape Key settings window) so repeated taps don't spam system dialogs.
internal enum KeyStroke {
	static func send(keyCode: CGKeyCode, flags: CGEventFlags) {
		guard AXIsProcessTrusted() else {
			Roger.debug("[KeyStroke] Accessibility permission required to send key code \(keyCode).")
			return
		}
		let source = CGEventSource(stateID: .hidSystemState)
		if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
			down.flags = flags
			down.post(tap: .cghidEventTap)
		}
		if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
			up.flags = flags
			up.post(tap: .cghidEventTap)
		}
	}
}

/// Base class for contextual AI Touch Bars pushed on top of Pock's main bar
/// (Antigravity quota panel, Claude / ChatGPT quick bars, ...).
///
/// Subclasses provide their own `makeTouchBar()` / item factory and can use
/// `makeEscapeItem(_:)` and `makeBackToDockItem(_:)` for the shared left-side controls.
internal class AIOverlayTouchBarController: PKTouchBarController {

	/// Bundle ID of the frontmost app this overlay is shown for (used for ESC rule lookup).
	var activeBundleIdentifier: String = ""

	/// Invoked when the user taps "Dock" to temporarily return to Pock's main bar.
	var onRequestBackToDock: (() -> Void)?

	private var escapeKey: EscapeKeyItem?
	private var dockButton: NSButton?
	private var dockContainer: NSView?
	private var dockWidth: NSLayoutConstraint?

	override func didLoad() {
		super.didLoad()
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(escapeKeySettingsDidChange),
			name: .didChangeEscapeKeySettings,
			object: nil
		)
		// The esc / Dock components can be switched on and off in the widgets manager.
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(escapeKeySettingsDidChange),
			name: .didChangeAIModuleSettings,
			object: nil
		)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	override func present() {
		guard AppController.shared.isLocked == false, isVisible == false else {
			return
		}
		isVisible = true
		presentModalBar()
		overlayDidPresent()
	}

	/// Hook for subclasses, called after the bar is (re)presented through `present()`.
	func overlayDidPresent() {}

	/// Re-asserts this Touch Bar on top if macOS displaced it (app restart, IME, system sheet...).
	func reassertOnTop() {
		guard AppController.shared.isLocked == false,
			  AppController.shared.isHiddenByUser == false,
			  isVisible else {
			return
		}
		presentModalBar()
	}

	func presentModalBar() {
		let placement: Int64
		switch Preferences[.layoutStyle] as LayoutStyle {
		case .withControlStrip:
			placement = 0
		case .fullWidth:
			placement = 1
		}
		if #available(macOS 10.14, *) {
			NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		} else {
			NSTouchBar.presentSystemModalFunctionBar(touchBar, placement: placement, systemTrayItemIdentifier: nil)
		}
		async(after: 0.08) {
			TouchBarHelper.hideCloseButtonIfNeeded()
		}
	}

	// MARK: Shared items

	func makeEscapeItem(_ identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem {
		let escape = EscapeKeyItem(identifier: identifier)
		escape.update(for: activeBundleIdentifier)
		escapeKey = escape
		return escape.item
	}

	func makeBackToDockItem(_ identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem {
		let item = NSCustomTouchBarItem(identifier: identifier)
		item.customizationLabel = "Dock"
		let container = NSView(frame: .zero)
		container.translatesAutoresizingMaskIntoConstraints = false
		container.heightAnchor.constraint(equalToConstant: 30).isActive = true
		let width = container.widthAnchor.constraint(equalToConstant: 52)
		width.isActive = true
		let button = NSButton(title: "Dock", target: self, action: #selector(didTapBackToDock))
		button.bezelColor = NSColor(white: 0.26, alpha: 1.0)
		button.translatesAutoresizingMaskIntoConstraints = false
		dockButton = button
		dockContainer = container
		dockWidth = width
		item.view = container
		updateDockButtonAppearance()
		return item
	}

	/// Shows or hides the Dock button according to the "Dock" component switch.
	func updateDockButtonAppearance() {
		guard let button = dockButton, let container = dockContainer else { return }
		if AIModuleRegistry.shared.dockButton.isEnabled {
			if button.superview !== container {
				container.addSubview(button)
				NSLayoutConstraint.activate([
					button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
					button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
					button.topAnchor.constraint(equalTo: container.topAnchor),
					button.bottomAnchor.constraint(equalTo: container.bottomAnchor)
				])
			}
			dockWidth?.constant = 52
		} else {
			button.removeFromSuperview()
			dockWidth?.constant = 0
		}
		container.needsLayout = true
		container.superview?.needsLayout = true
	}

	func updateEscapeKeyAppearance() {
		escapeKey?.update(for: activeBundleIdentifier)
		updateDockButtonAppearance()
	}

	@objc func escapeKeySettingsDidChange() {
		updateEscapeKeyAppearance()
	}

	@objc private func didTapBackToDock() {
		onRequestBackToDock?()
	}
}
