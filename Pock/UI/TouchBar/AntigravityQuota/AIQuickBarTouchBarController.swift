//
//  AIQuickBarTouchBarController.swift
//  Pock
//

import Cocoa
import ApplicationServices
import PockKit

private extension NSTouchBarItem.Identifier {
	static let aiQuickEscape = NSTouchBarItem.Identifier("com.pigigaldi.pock.aiquick.escape")
	static let aiQuickBackToDock = NSTouchBarItem.Identifier("com.pigigaldi.pock.aiquick.backToDock")
	static let aiQuickActions = NSTouchBarItem.Identifier("com.pigigaldi.pock.aiquick.actions")
}

internal struct AIAppQuickAction {
	let title: String
	let keyCode: CGKeyCode
	let flags: CGEventFlags
	let accent: Bool
}

internal struct AIAppProfile {
	let bundleIdentifiers: Set<String>
	let displayName: String
	let accentColor: NSColor
	let actions: [AIAppQuickAction]

	static let claudeDesktop = AIAppProfile(
		bundleIdentifiers: ["com.anthropic.claudefordesktop"],
		displayName: "Claude",
		accentColor: NSColor(calibratedRed: 0.85, green: 0.47, blue: 0.34, alpha: 1.0),
		actions: [
			AIAppQuickAction(title: "新建对话", keyCode: 0x2D, flags: .maskCommand, accent: true),       // ⌘N
			AIAppQuickAction(title: "搜索", keyCode: 0x28, flags: .maskCommand, accent: false),           // ⌘K
			AIAppQuickAction(title: "侧边栏", keyCode: 0x2A, flags: .maskCommand, accent: false),          // ⌘\
			AIAppQuickAction(title: "停止生成", keyCode: 0x35, flags: [], accent: false),                  // Esc
			AIAppQuickAction(title: "设置", keyCode: 0x2B, flags: .maskCommand, accent: false)            // ⌘,
		]
	)

	static let chatGPTDesktop = AIAppProfile(
		bundleIdentifiers: ["com.openai.codex", "com.openai.chat"],
		displayName: "ChatGPT",
		accentColor: NSColor(calibratedRed: 0.06, green: 0.64, blue: 0.50, alpha: 1.0),
		actions: [
			AIAppQuickAction(title: "新建对话", keyCode: 0x2D, flags: .maskCommand, accent: true),        // ⌘N
			AIAppQuickAction(title: "搜索", keyCode: 0x28, flags: .maskCommand, accent: false),            // ⌘K
			AIAppQuickAction(title: "侧边栏", keyCode: 0x01, flags: [.maskCommand, .maskShift], accent: false), // ⇧⌘S
			AIAppQuickAction(title: "临时对话", keyCode: 0x2D, flags: [.maskCommand, .maskShift], accent: false), // ⇧⌘N
			AIAppQuickAction(title: "设置", keyCode: 0x2B, flags: .maskCommand, accent: false)             // ⌘,
		]
	)

	static let allProfiles: [AIAppProfile] = [.claudeDesktop, .chatGPTDesktop]

	static func profile(for bundleIdentifier: String?) -> AIAppProfile? {
		guard let id = bundleIdentifier else { return nil }
		return allProfiles.first(where: { $0.bundleIdentifiers.contains(id) })
	}
}

/// Contextual Touch Bar quick-action panel for AI desktop apps (Claude Desktop, ChatGPT/Codex).
internal final class AIQuickBarTouchBarController: PKTouchBarController {

	var profile: AIAppProfile = .claudeDesktop
	var activeBundleIdentifier: String = "com.anthropic.claudefordesktop"
	var onRequestBackToDock: (() -> Void)?

	private var escapeContainerView: NSView?
	private var escapeButton: NSButton?
	private var escapeWidthConstraint: NSLayoutConstraint?

	override func didLoad() {
		super.didLoad()
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(escapeSettingsDidChange),
			name: .didChangeEscapeKeySettings,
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
	}

	func reassertOnTop() {
		guard AppController.shared.isLocked == false,
			  AppController.shared.isHiddenByUser == false,
			  isVisible else {
			return
		}
		presentModalBar()
	}

	private func presentModalBar() {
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

	override func makeTouchBar() -> NSTouchBar? {
		let bar = NSTouchBar()
		bar.delegate = self
		bar.defaultItemIdentifiers = [.aiQuickEscape, .aiQuickBackToDock, .aiQuickActions]
		return bar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		switch identifier {
		case .aiQuickEscape:
			let item = NSCustomTouchBarItem(identifier: .aiQuickEscape)
			let container = NSView(frame: .zero)
			container.translatesAutoresizingMaskIntoConstraints = false
			let widthConstraint = container.widthAnchor.constraint(equalToConstant: CGFloat(Preferences[.escapeKeyWidth] as Double))
			widthConstraint.isActive = true
			container.heightAnchor.constraint(equalToConstant: 30).isActive = true

			let button = NSButton(title: "esc", target: self, action: #selector(didTapEscapeKey))
			button.translatesAutoresizingMaskIntoConstraints = false

			self.escapeContainerView = container
			self.escapeButton = button
			self.escapeWidthConstraint = widthConstraint
			item.view = container
			updateEscapeKeyAppearance()
			return item

		case .aiQuickBackToDock:
			let item = NSCustomTouchBarItem(identifier: .aiQuickBackToDock)
			let button = NSButton(title: "Dock", target: self, action: #selector(didTapBackToDock))
			button.bezelColor = NSColor(white: 0.26, alpha: 1.0)
			button.widthAnchor.constraint(equalToConstant: 52).isActive = true
			item.view = button
			return item

		case .aiQuickActions:
			let item = NSCustomTouchBarItem(identifier: .aiQuickActions)
			let stack = NSStackView(frame: .zero)
			stack.orientation = .horizontal
			stack.alignment = .centerY
			stack.distribution = .fill
			stack.spacing = 6
			stack.translatesAutoresizingMaskIntoConstraints = false
			stack.heightAnchor.constraint(equalToConstant: 30).isActive = true

			// App badge pill
			let badge = NSView(frame: .zero)
			badge.wantsLayer = true
			badge.layer?.cornerRadius = 6
			badge.layer?.backgroundColor = profile.accentColor.withAlphaComponent(0.24).cgColor
			badge.layer?.borderWidth = 1.0
			badge.layer?.borderColor = profile.accentColor.withAlphaComponent(0.65).cgColor
			badge.translatesAutoresizingMaskIntoConstraints = false

			let dot = NSView(frame: .zero)
			dot.wantsLayer = true
			dot.layer?.cornerRadius = 3
			dot.layer?.backgroundColor = profile.accentColor.cgColor
			dot.translatesAutoresizingMaskIntoConstraints = false

			let nameLabel = NSTextField(labelWithString: profile.displayName)
			nameLabel.font = .systemFont(ofSize: 11, weight: .semibold)
			nameLabel.textColor = .white
			nameLabel.translatesAutoresizingMaskIntoConstraints = false

			badge.addSubview(dot)
			badge.addSubview(nameLabel)
			NSLayoutConstraint.activate([
				badge.heightAnchor.constraint(equalToConstant: 30),
				dot.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 9),
				dot.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
				dot.widthAnchor.constraint(equalToConstant: 6),
				dot.heightAnchor.constraint(equalToConstant: 6),
				nameLabel.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
				nameLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -9),
				nameLabel.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
			])
			stack.addArrangedSubview(badge)

			// Action buttons
			for (idx, action) in profile.actions.enumerated() {
				let btn = NSButton(title: action.title, target: self, action: #selector(didTapActionButton(_:)))
				btn.tag = idx
				btn.bezelColor = action.accent ? profile.accentColor : NSColor(white: 0.24, alpha: 1.0)
				btn.translatesAutoresizingMaskIntoConstraints = false
				btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
				btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
				stack.addArrangedSubview(btn)
			}

			item.view = stack
			return item

		default:
			return nil
		}
	}

	private func updateEscapeKeyAppearance() {
		guard let container = escapeContainerView,
			  let button = escapeButton,
			  let widthConstraint = escapeWidthConstraint else {
			return
		}
		let shouldShow = Preferences.shouldShowEscapeKey(for: activeBundleIdentifier)
		let width = CGFloat(Preferences[.escapeKeyWidth] as Double)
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
			widthConstraint.constant = width
		} else {
			button.removeFromSuperview()
			widthConstraint.constant = 0
		}
		container.needsLayout = true
		container.superview?.needsLayout = true
	}

	@objc private func escapeSettingsDidChange() {
		updateEscapeKeyAppearance()
	}

	@objc private func didTapActionButton(_ sender: NSButton) {
		let idx = sender.tag
		guard idx >= 0, idx < profile.actions.count else { return }
		let action = profile.actions[idx]
		sendKeyStroke(keyCode: action.keyCode, flags: action.flags)
	}

	@objc private func didTapBackToDock() {
		onRequestBackToDock?()
	}

	@objc private func didTapEscapeKey() {
		sendKeyStroke(keyCode: 0x35, flags: [])
	}

	private func sendKeyStroke(keyCode: CGKeyCode, flags: CGEventFlags) {
		let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
		guard AXIsProcessTrustedWithOptions(options) else {
			Roger.debug("[AIQuickBarTouchBarController] Accessibility permission required to send shortcut.")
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
