//
//  WorkBuddyTouchBarController.swift
//  Lumi
//
//  Dedicated full-width Touch Bar controllers for WorkBuddy Domestic & International editions:
//  - No ESC button and no Dock button (user switches via keyboard shortcuts).
//  - Domestic (com.tencent.workbuddy.mac): Emerald green office/document layout
//    [● WB 办公] [■ 停止 (running)] [＋ 新任务] [模式] [传文件] [产物 / 侧边栏] [搜索] [设置]
//  - International (com.workbuddy.workbuddy-ai): Green & white research/coding/model layout
//    [◈ WB Intl] [■ 停止 (running)] [＋ 新任务] [模型] [Plan / Craft] [工作区 / 产物] [侧边栏] [设置]
//

import Cocoa
import PockKit

private extension NSTouchBarItem.Identifier {
	static let workBuddyPanel = NSTouchBarItem.Identifier("io.github.affectfuturetechnology.lumi.workbuddy.panel")
}

internal final class WorkBuddyTouchBarController: AIOverlayTouchBarController {

	var edition: WorkBuddyEdition = .domestic {
		didSet {
			applyEdition()
		}
	}

	private var service: WorkBuddyStatusService { return WorkBuddyStatusService.service(for: edition) }
	private var snapshot = WorkBuddySnapshot(edition: .domestic)
	private let actionsStack = NSStackView(frame: .zero)
	private var renderedKey: String?

	private static let neutralBg = NSColor(white: 0.22, alpha: 1.0)
	private static let stopRed = NSColor(srgbRed: 0.76, green: 0.18, blue: 0.16, alpha: 1.0)
	private static let cnGreen = NSColor(srgbRed: 0.03, green: 0.76, blue: 0.38, alpha: 1.0)
	private static let intlGreen = NSColor(srgbRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)

	override func didLoad() {
		super.didLoad()
		actionsStack.orientation = .horizontal
		actionsStack.alignment = .centerY
		actionsStack.distribution = .fill
		actionsStack.spacing = 6
		actionsStack.translatesAutoresizingMaskIntoConstraints = false
		actionsStack.heightAnchor.constraint(equalToConstant: 30).isActive = true
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(statusDidUpdate(_:)),
			name: .workBuddyStatusDidUpdate,
			object: nil
		)
	}

	private func applyEdition() {
		activeBundleIdentifier = edition.bundleIdentifier
		snapshot = service.currentSnapshot()
		service.startIfNeeded()
		renderedKey = nil
		renderButtons()
	}

	override func overlayDidPresent() {
		applyEdition()
		service.pollNow()
	}

	@objc private func statusDidUpdate(_ notification: Notification) {
		guard let next = notification.object as? WorkBuddySnapshot, next.edition == edition else { return }
		snapshot = next
		renderButtons()
	}

	// MARK: Touch Bar (full width, intentionally no ESC and no Dock button)

	override func makeTouchBar() -> NSTouchBar? {
		let bar = NSTouchBar()
		bar.delegate = self
		bar.defaultItemIdentifiers = [.workBuddyPanel]
		return bar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		guard identifier == .workBuddyPanel else { return nil }
		let item = NSCustomTouchBarItem(identifier: .workBuddyPanel)
		renderedKey = nil
		item.view = actionsStack
		renderButtons()
		return item
	}

	// MARK: Buttons

	private struct ButtonSpec {
		let action: WorkBuddyAction
		let title: String
		let bezel: NSColor
		let whiteRim: Bool
		let minWidth: CGFloat
	}

	private func visibleSpecs() -> [ButtonSpec] {
		let isRunning = snapshot.phase == .running
		var list: [ButtonSpec] = []

		if isRunning {
			list.append(ButtonSpec(action: .stop, title: "■ 停止", bezel: Self.stopRed, whiteRim: false, minWidth: 70))
		}

		switch edition {
		case .domestic:
			list.append(ButtonSpec(action: .newTask, title: "＋ 新任务", bezel: Self.cnGreen, whiteRim: false, minWidth: 84))
			let modeText = snapshot.modeLabel.map { "模式 · \($0) ▾" } ?? "模式 · 办公 ▾"
			list.append(ButtonSpec(action: .mode, title: modeText, bezel: Self.neutralBg, whiteRim: false, minWidth: 96))
			list.append(ButtonSpec(action: .attach, title: "传文件", bezel: Self.neutralBg, whiteRim: false, minWidth: 74))
			list.append(ButtonSpec(action: .artifacts, title: "产物 / 侧边栏", bezel: Self.neutralBg, whiteRim: false, minWidth: 96))
			if !isRunning {
				list.append(ButtonSpec(action: .search, title: "搜索", bezel: Self.neutralBg, whiteRim: false, minWidth: 62))
			}
			list.append(ButtonSpec(action: .settings, title: "设置", bezel: Self.neutralBg, whiteRim: false, minWidth: 58))

		case .international:
			list.append(ButtonSpec(action: .newTask, title: "＋ 新任务", bezel: Self.intlGreen, whiteRim: true, minWidth: 84))
			let modelText = snapshot.modelLabel.map { "模型 · \($0) ▾" } ?? "模型 ▾"
			list.append(ButtonSpec(action: .model, title: modelText, bezel: Self.neutralBg, whiteRim: false, minWidth: 104))
			let modeText = snapshot.modeLabel ?? "Plan / Craft"
			list.append(ButtonSpec(action: .mode, title: modeText, bezel: Self.neutralBg, whiteRim: false, minWidth: 88))
			list.append(ButtonSpec(action: .artifacts, title: "工作区 / 产物", bezel: Self.neutralBg, whiteRim: false, minWidth: 96))
			if !isRunning {
				list.append(ButtonSpec(action: .sidebar, title: "侧边栏", bezel: Self.neutralBg, whiteRim: false, minWidth: 64))
			}
			list.append(ButtonSpec(action: .settings, title: "设置", bezel: Self.neutralBg, whiteRim: false, minWidth: 58))
		}
		return list
	}

	private func renderButtons() {
		let specs = visibleSpecs()
		let key = "\(edition.rawValue)|" + specs.map { "\($0.action):\($0.title)" }.joined(separator: "|")
		guard key != renderedKey else { return }
		renderedKey = key

		actionsStack.arrangedSubviews.forEach { view in
			actionsStack.removeArrangedSubview(view)
			view.removeFromSuperview()
		}

		actionsStack.addArrangedSubview(makeBadgePill())

		for spec in specs {
			let btn = NSButton(title: spec.title, target: self, action: #selector(didTapAction(_:)))
			btn.tag = WorkBuddyAction.allCases.firstIndex(of: spec.action) ?? 0
			btn.bezelColor = spec.bezel
			btn.font = .systemFont(ofSize: 12, weight: .medium)
			btn.translatesAutoresizingMaskIntoConstraints = false
			btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
			btn.widthAnchor.constraint(greaterThanOrEqualToConstant: spec.minWidth).isActive = true
			if spec.whiteRim {
				btn.wantsLayer = true
				btn.layer?.cornerRadius = 6
				btn.layer?.borderWidth = 1.0
				btn.layer?.borderColor = NSColor(white: 1.0, alpha: 0.72).cgColor
			}
			actionsStack.addArrangedSubview(btn)
		}
	}

	private func makeBadgePill() -> NSView {
		let pill = NSButton(title: edition.badgeTitle, target: self, action: #selector(didTapBadge))
		pill.isBordered = false
		pill.wantsLayer = true
		pill.layer?.cornerRadius = 6
		pill.layer?.borderWidth = 1.1
		pill.font = .systemFont(ofSize: 11.5, weight: .semibold)
		pill.contentTintColor = .white
		switch edition {
		case .domestic:
			pill.layer?.backgroundColor = Self.cnGreen.withAlphaComponent(0.24).cgColor
			pill.layer?.borderColor = NSColor(srgbRed: 0.20, green: 0.83, blue: 0.60, alpha: 0.85).cgColor
		case .international:
			pill.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.16).cgColor
			pill.layer?.borderColor = NSColor(white: 1.0, alpha: 0.88).cgColor
		}
		pill.translatesAutoresizingMaskIntoConstraints = false
		pill.heightAnchor.constraint(equalToConstant: 30).isActive = true
		pill.widthAnchor.constraint(equalToConstant: 82).isActive = true
		return pill
	}

	@objc private func didTapBadge() {
		service.pollNow()
	}

	@objc private func didTapAction(_ sender: NSButton) {
		let all = WorkBuddyAction.allCases
		guard all.indices.contains(sender.tag) else { return }
		service.perform(all[sender.tag])
	}
}
