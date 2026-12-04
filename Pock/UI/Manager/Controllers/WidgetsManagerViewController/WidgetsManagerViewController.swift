//
//  WidgetsManagerViewController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 30/04/21.
//

import Cocoa
import PockKit
import TinyConstraints

class WidgetsManagerViewController: NSViewController {
	
	// MARK: Cell Identifiers
	
	private enum CellIdentifiers {
		static let widgetCell: NSUserInterfaceItemIdentifier = NSUserInterfaceItemIdentifier("widgetCellIdentifier")
	}
	
    // MARK: UI Elements
	///
	/// Common UI elements
	@IBOutlet private weak var tableView: NSTableView!
	/// Selected widget's UI elements
	@IBOutlet private weak var widgetNameLabel: NSTextField!
	@IBOutlet private weak var widgetAuthorLabel: NSTextField!
	@IBOutlet private weak var widgetVersionLabel: NSTextField!
	@IBOutlet private weak var widgetInstallButton: NSButton!
	@IBOutlet private weak var widgetUpdateButton: NSButton!
	@IBOutlet private weak var widgetUninstallButton: NSButton!
	@IBOutlet private weak var widgetUpdateStatusLabel: NSTextField!
	@IBOutlet private weak var widgetPreferencesContainer: NSView!
	@IBOutlet private weak var widgetPreferencesStatusLabel: NSTextField!
    @IBOutlet private weak var widgetPreferencesHorizontalLine: NSView!
    @IBOutlet private weak var widgetPreferencesResetButton: NSButton!
	
	@IBOutlet private weak var checkForWidgetsUpdateButton: NSButton!
	
	// MARK: Data
	
	private var widgets: [PKWidgetInfo] {
		return WidgetsLoader.installedWidgets.sorted(by: { $0.name < $1.name })
	}

	private enum Row {
		case header(String)
		case widget(PKWidgetInfo)
		case module(AIModule)
	}
	/// Installed widgets, then the built-in AI modules.
	private var rows: [Row] {
		return [.header("widgets-manager.section.widgets".localized)]
			+ widgets.map { .widget($0) }
			+ [.header("widgets-manager.section.ai".localized)]
			+ AIModuleRegistry.shared.modules.map { .module($0) }
	}
	private var selectedModule: AIModule?
	private var moduleSettings: NSViewController?
	private var selectedWidget: PKWidgetInfo? {
		didSet {
			if let widget = selectedWidget {
				selectedWidgetNewVersion = Updater.newVersion(for: widget)
			} else {
				selectedWidgetNewVersion = nil
			}
			updateUIElementsForSelectedWidget()
			updatePreferencesContainerForSelectedPreferences()
		}
	}
	private var selectedPreferences: PKWidgetPreference?
	private var selectedWidgetNewVersion: Updater.WidgetVersion?
	
	/// Set of disabled widget's `bundleIdentifier` to avoid user selection
	private var disabledWidgets: Set<String> = []
	
	// MARK: Overrides
	
	override var title: String? {
		get {
			return "widgets-manager.list.title".localized
		}
		set {
			view.window?.title = newValue ?? ""
		}
	}
	
	override func viewDidLoad() {
		super.viewDidLoad()
		self.tableView.register(NSNib(nibNamed: "PKWidgetCellView", bundle: .main), forIdentifier: CellIdentifiers.widgetCell)
		self.configureUIElements()
		self.selectedWidget = widgets.first
		tableView.selectRowIndexes(IndexSet(integer: widgets.isEmpty ? 2 : 1), byExtendingSelection: false)
		if AppController.shared.isVisible == false {
			AppController.shared.reload(shouldFetchLatestVersions: false)
		}
		NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .didLoadWidgets, object: nil)
	}
	
	override func viewWillAppear() {
		super.viewWillAppear()
		NSApp.activate(ignoringOtherApps: true)
	}
	
	override func viewWillDisappear() {
		super.viewWillDisappear()
		NSApp.deactivate()
	}
	
	private func configureUIElements() {
        widgetUpdateButton.title = "general.action.update".localized
        widgetUninstallButton.title = "general.action.remove".localized
		checkForWidgetsUpdateButton.title = "general.action.check-for-updates".localized
		widgetInstallButton.title = "menu.widgets.install-widget".localized
        widgetPreferencesResetButton.title = "widgets-manager.list.reset-preferences".localized
	}
	
	deinit {
		NotificationCenter.default.removeObserver(self)
		selectedWidget = nil
		Roger.debug("[WidgetsManager][List] - deinit")
	}
	
}

// MARK: Methods

extension WidgetsManagerViewController {
	
	@objc private func reload() {
		async { [weak self] in
            if let selectedIndex = self?.tableView.selectedRowIndexes {
                self?.tableView.reloadData()
                self?.tableView.selectRowIndexes(selectedIndex, byExtendingSelection: false)
            } else {
                self?.tableView.reloadData()
            }
		}
	}
	
	private func updatePreferredContentSize() {
		let frame = widgetPreferencesContainer.convert(widgetPreferencesContainer.visibleRect, to: view)
		self.preferredContentSize = NSSize(
			width: frame.origin.x + frame.size.width,
			height: frame.origin.y + frame.size.height
		)
		self.view.layout()
	}
	
	private func updateUIElementsForSelectedWidget() {
		if let module = selectedModule {
			widgetNameLabel.stringValue = module.name
			widgetAuthorLabel.stringValue = module.summary
			widgetVersionLabel.stringValue = "ai-module.builtin".localized
			widgetUninstallButton.isEnabled = false
			widgetUpdateButton.isEnabled = false
			widgetUpdateButton.isHighlighted = false
			widgetUpdateStatusLabel.isHidden = true
			return
		}
		guard let widget = selectedWidget else {
			widgetNameLabel.stringValue = "widgets-manager.list.select-widget".localized
			widgetAuthorLabel.stringValue = "--"
			widgetVersionLabel.stringValue = "--"
			widgetUninstallButton.isEnabled = false
			widgetUpdateButton.isEnabled = false
			widgetUpdateButton.isHighlighted = false
			widgetUpdateStatusLabel.isHidden = true
			return
		}
		widgetNameLabel.stringValue = widget.name
		widgetAuthorLabel.stringValue = widget.author
		widgetVersionLabel.stringValue = widget.fullVersion
		widgetUninstallButton.isEnabled = true
		widgetUpdateButton.isEnabled = selectedWidgetNewVersion?.version != nil
		widgetUpdateButton.isHighlighted = widgetUpdateButton.isEnabled
		widgetUpdateStatusLabel.isHidden = selectedWidgetNewVersion?.error == nil
		widgetUpdateStatusLabel.stringValue = selectedWidgetNewVersion?.error?.description ?? "error.unknown".localized
	}
	
	private func updatePreferencesContainerForSelectedPreferences() {
		if let module = selectedModule {
			unloadPreferencesContainerWithTitle("widgets-manager.list.no-preferences".localized)
			guard let settings = module.makeSettingsViewController() else { return }
			moduleSettings = settings
			embedPreferences(settings)
			widgetPreferencesResetButton.isHidden = true
			return
		}
		guard let widget = selectedWidget, let clss = widget.preferencesClass as? PKWidgetPreference.Type else {
			unloadPreferencesContainerWithTitle("widgets-manager.list.no-preferences".localized)
			selectedPreferences = nil
			return
		}
		if disabledWidgets.contains(where: { $0 == widget.bundleIdentifier }) {
			unloadPreferencesContainerWithTitle("widgets-manager.list.did-update".localized)
		} else {
			unloadPreferencesContainerWithTitle("widgets-manager.loading-preferences".localized)
			selectedPreferences = clss.init(nibName: clss.nibName, bundle: Bundle(for: clss))
			loadPreferencesContainerForSelectedPreferences()
		}
	}
	
	private func loadPreferencesContainerForSelectedPreferences() {
		guard let preferences = selectedPreferences else {
			return
		}
		embedPreferences(preferences)
	}

	private func embedPreferences(_ preferences: NSViewController) {
		widgetPreferencesStatusLabel.stringValue = ""
		widgetPreferencesStatusLabel.isHidden = true
		addChild(preferences)
		widgetPreferencesContainer.addSubview(preferences.view)
		preferences.view.edgesToSuperview()
        widgetPreferencesHorizontalLine.isHidden = false
        widgetPreferencesResetButton.isHidden = false
		async { [weak self] in
			self?.updatePreferredContentSize()
		}
	}
	
	private func unloadPreferencesContainerWithTitle(_ title: String) {
        widgetPreferencesHorizontalLine.isHidden = true
        widgetPreferencesResetButton.isHidden = true
        selectedPreferences?.view.removeFromSuperview()
		selectedPreferences?.removeFromParent()
		selectedPreferences = nil
		moduleSettings?.view.removeFromSuperview()
		moduleSettings?.removeFromParent()
		moduleSettings = nil
		widgetPreferencesStatusLabel.stringValue = title
		widgetPreferencesStatusLabel.isHidden = false
	}
	
	internal func presentWidgetInstallPanel(withInitialState state: WidgetsInstaller.State) {
		let controller = WidgetsInstallViewController()
		controller.state = state
		presentAsSheet(controller)
	}
	
	@IBAction internal func presentWidgetInstallerPanelFrom(_ button: NSButton) {
		let state: WidgetsInstaller.State
		switch button {
		case widgetInstallButton:
			state = .dragdrop
		case widgetUpdateButton:
			guard let widget = selectedWidget, let newVersion = selectedWidgetNewVersion?.version else {
				return
			}
			state = .update(widget: widget, version: newVersion)
		case widgetUninstallButton:
			guard let widget = selectedWidget else {
				return
			}
			state = .remove(widget: widget)
		default:
			return
		}
		presentWidgetInstallPanel(withInitialState: state)
	}
	
	@IBAction private func checkForWidgetsUpdates(_ sender: Any?) {
		checkForWidgetsUpdateButton.isEnabled = false
		checkForWidgetsUpdateButton.title = "general.action.checking".localized
		AppController.shared.fetchLatestVersions { [weak self] in
			dsleep(1)
			self?.checkForWidgetsUpdateButton.isEnabled = true
			self?.checkForWidgetsUpdateButton.title = "general.action.check-for-updates".localized
			self?.reload()
		}
	}
    
    @IBAction private func resetWidgetPreferences(_ sender: Any?) {
        selectedPreferences?.reset()
        unloadPreferencesContainerWithTitle("Resetting preferences to default values…")
        async(after: 1.325) { [weak self] in
            self?.updatePreferencesContainerForSelectedPreferences()
        }
    }
	
}

// MARK: Table - Data Source

extension WidgetsManagerViewController: NSTableViewDataSource {
	
	func numberOfRows(in tableView: NSTableView) -> Int {
		return rows.count
	}
	
	func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
		if case .header = rows[row] {
			return 24
		}
		return 44
	}
	
	func tableView(_ tableView: NSTableView, sizeToFitWidthOfColumn column: Int) -> CGFloat {
		return 220
	}
	
}

// MARK: Table - Delegate

extension WidgetsManagerViewController: NSTableViewDelegate {
	
	/// View for cell in row
	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
		let widget: PKWidgetInfo
		switch rows[row] {
		case .header(let title):
			let label = NSTextField(labelWithString: title)
			label.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
			label.textColor = .secondaryLabelColor
			let header = NSTableCellView()
			header.addSubview(label)
			label.leftToSuperview(offset: 8)
			label.centerYToSuperview()
			return header
		case .module(let module):
			return AIModuleCellView(module: module)
		case .widget(let info):
			widget = info
		}
		/// Check for cell
		guard let cell = tableView.makeView(withIdentifier: CellIdentifiers.widgetCell, owner: nil) as? PKWidgetCellView else {
			return nil
		}
		let disabled = disabledWidgets.contains(where: { $0 == widget.bundleIdentifier })
		/// Setup cell
		cell.status.image = NSImage(named: widget.loaded ? NSImage.statusAvailableName : NSImage.statusUnavailableName)
		cell.name.stringValue = widget.name
		cell.name.alphaValue  = disabled ? 0.475 : 1
        let newVersion = Updater.newVersion(for: widget)
        cell.badge.isHidden = disabled || newVersion.version == nil && newVersion.error == nil
		/// Return
		return cell
	}
	
	func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
		if case .header = rows[row] {
			return true
		}
		return false
	}

	func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
		return !self.tableView(tableView, isGroupRow: row)
	}

	func tableViewSelectionDidChange(_ notification: Notification) {
		let row = tableView.selectedRow
		guard row > -1, row < rows.count else {
			selectedModule = nil
			selectedWidget = nil
			return
		}
		switch rows[row] {
		case .widget(let widget):
			selectedModule = nil
			selectedWidget = widget
		case .module(let module):
			selectedModule = module
			selectedWidget = nil
		case .header:
			break
		}
	}
	
}

// MARK: AI module cell

/// Icon, name, one-line description and on/off switch for a built-in AI module.
private final class AIModuleCellView: NSTableCellView {

	private let module: AIModule

	init(module: AIModule) {
		self.module = module
		super.init(frame: .zero)
		toolTip = module.summary
		let icon = NSImageView(image: module.icon ?? NSImage())
		icon.contentTintColor = .controlAccentColor
		let name = NSTextField(labelWithString: module.name)
		name.font = .systemFont(ofSize: NSFont.systemFontSize)
		name.lineBreakMode = .byTruncatingTail
		let summary = NSTextField(labelWithString: module.summary)
		summary.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
		summary.textColor = .secondaryLabelColor
		summary.lineBreakMode = .byTruncatingTail
		let toggle = NSSwitch()
		toggle.controlSize = .mini
		toggle.state = module.isEnabled ? .on : .off
		toggle.target = self
		toggle.action = #selector(didToggle(_:))
		[icon, name, summary, toggle].forEach { addSubview($0) }
		icon.leftToSuperview(offset: 8)
		icon.centerYToSuperview()
		icon.width(18)
		icon.height(18)
		toggle.rightToSuperview(offset: -8)
		toggle.centerYToSuperview()
		name.leftToRight(of: icon, offset: 8)
		name.rightToLeft(of: toggle, offset: -6)
		name.topToSuperview(offset: 5)
		summary.leftToRight(of: icon, offset: 8)
		summary.rightToLeft(of: toggle, offset: -6)
		summary.topToBottom(of: name, offset: 1)
		name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	@objc private func didToggle(_ sender: NSSwitch) {
		module.isEnabled = sender.state == .on
	}
	
}
