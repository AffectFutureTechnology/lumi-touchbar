//
//  ClaudeDesktopTouchBarController.swift
//  Pock
//
//  Touch Bar shown while Claude Desktop (com.anthropic.claudefordesktop) is frontmost.
//
//  [esc] [Dock] [停止 (only while a reply is generating)] [新对话] [搜索] [模型 · Opus 5.5] [侧边栏] [设置]
//
//  Shortcuts are sent as key strokes; the model picker and Stop are pressed through
//  the Accessibility API (ClaudeDesktopStatusService), which also reads the model name.
//

import Cocoa
import PockKit

private extension NSTouchBarItem.Identifier {
	static let claudeEscape = NSTouchBarItem.Identifier("io.github.affectfuturetechnology.lumi.claude.escape")
	static let claudeBackToDock = NSTouchBarItem.Identifier("io.github.affectfuturetechnology.lumi.claude.backToDock")
	static let claudePanel = NSTouchBarItem.Identifier("io.github.affectfuturetechnology.lumi.claude.panel")
}

/// Claude Desktop quick-action bar.
internal final class ClaudeDesktopTouchBarController: AIOverlayTouchBarController {

	static func handles(_ bundleIdentifier: String?) -> Bool {
		return bundleIdentifier == ClaudeDesktopStatusService.bundleIdentifier
	}

	private enum QuickAction: String {
		case stop, newChat, search, model, sidebar, settings
	}

	private static let accent = NSColor(calibratedRed: 0.85, green: 0.47, blue: 0.34, alpha: 1.0)
	private static let neutral = NSColor(white: 0.24, alpha: 1.0)
	private static let stopRed = NSColor(calibratedRed: 0.75, green: 0.18, blue: 0.16, alpha: 1.0)

	private var desktop = ClaudeDesktopSnapshot()
	private let actionsStack = NSStackView(frame: .zero)
	private var actionsKey: String?

	override func didLoad() {
		super.didLoad()
		activeBundleIdentifier = ClaudeDesktopStatusService.bundleIdentifier
		actionsStack.orientation = .horizontal
		actionsStack.alignment = .centerY
		actionsStack.spacing = 6
		actionsStack.translatesAutoresizingMaskIntoConstraints = false
		actionsStack.heightAnchor.constraint(equalToConstant: 30).isActive = true
		ClaudeDesktopStatusService.shared.startIfNeeded()
		NotificationCenter.default.addObserver(self, selector: #selector(desktopStatusDidUpdate(_:)), name: .claudeDesktopStatusDidUpdate, object: nil)
	}

	override func overlayDidPresent() {
		desktop = ClaudeDesktopStatusService.shared.currentSnapshot()
		ClaudeDesktopStatusService.shared.pollNow()
		renderActions()
	}

	@objc private func desktopStatusDidUpdate(_ notification: Notification) {
		if let snapshot = notification.object as? ClaudeDesktopSnapshot {
			desktop = snapshot
			renderActions()
		}
	}

	// MARK: Touch Bar

	override func makeTouchBar() -> NSTouchBar? {
		let bar = NSTouchBar()
		bar.delegate = self
		bar.defaultItemIdentifiers = [.claudeEscape, .claudeBackToDock, .claudePanel]
		return bar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		switch identifier {
		case .claudeEscape:
			return makeEscapeItem(.claudeEscape)
		case .claudeBackToDock:
			return makeBackToDockItem(.claudeBackToDock)
		case .claudePanel:
			let item = NSCustomTouchBarItem(identifier: .claudePanel)
			actionsKey = nil
			item.view = actionsStack
			renderActions()
			return item
		default:
			return nil
		}
	}

	// MARK: Buttons

	private func visibleActions() -> [QuickAction] {
		var actions: [QuickAction] = []
		if desktop.phase.isGenerating { actions.append(.stop) }
		actions.append(contentsOf: [.newChat, .search])
		// The model picker needs the accessibility tree; hide it when it can't be pressed.
		if desktop.canPickModel { actions.append(.model) }
		actions.append(contentsOf: [.sidebar, .settings])
		return actions
	}

	private func renderActions() {
		let actions = visibleActions()
		let key = actions.map { $0.rawValue }.joined(separator: ",") + "|" + (desktop.modelName ?? "")
		guard key != actionsKey else { return }
		actionsKey = key
		actionsStack.arrangedSubviews.forEach { view in
			actionsStack.removeArrangedSubview(view)
			view.removeFromSuperview()
		}
		actions.forEach { actionsStack.addArrangedSubview(makeButton(for: $0)) }
	}

	private func makeButton(for action: QuickAction) -> NSButton {
		let title: String
		let symbol: String
		switch action {
		case .stop: title = "停止"; symbol = "stop.fill"
		case .newChat: title = "新对话"; symbol = "square.and.pencil"
		case .search: title = "搜索"; symbol = "magnifyingglass"
		case .model: title = desktop.modelName ?? "模型"; symbol = "cpu"
		case .sidebar: title = "侧边栏"; symbol = "sidebar.left"
		case .settings: title = "设置"; symbol = "gearshape"
		}
		let button: NSButton
		if #available(macOS 11.0, *), let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
			button = NSButton(title: title, image: image, target: self, action: #selector(didTapAction(_:)))
			button.imagePosition = .imageLeading
		} else {
			button = NSButton(title: title, target: self, action: #selector(didTapAction(_:)))
		}
		button.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
		switch action {
		case .stop: button.bezelColor = Self.stopRed
		case .newChat: button.bezelColor = Self.accent
		default: button.bezelColor = Self.neutral
		}
		button.translatesAutoresizingMaskIntoConstraints = false
		button.heightAnchor.constraint(equalToConstant: 30).isActive = true
		button.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
		return button
	}

	@objc private func didTapAction(_ sender: NSButton) {
		guard let raw = sender.identifier?.rawValue, let action = QuickAction(rawValue: raw) else { return }
		let service = ClaudeDesktopStatusService.shared
		switch action {
		case .stop:
			if !service.perform(.stop) {
				KeyStroke.send(keyCode: 0x35, flags: []) // Esc
			}
		case .newChat:
			KeyStroke.send(keyCode: 0x2D, flags: .maskCommand) // ⌘N
		case .search:
			KeyStroke.send(keyCode: 0x28, flags: .maskCommand) // ⌘K
		case .model:
			service.perform(.pickModel)
		case .sidebar:
			KeyStroke.send(keyCode: 0x2A, flags: .maskCommand) // ⌘\
		case .settings:
			KeyStroke.send(keyCode: 0x2B, flags: .maskCommand) // ⌘,
		}
	}
}
