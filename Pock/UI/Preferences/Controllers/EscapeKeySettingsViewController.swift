//
//  EscapeKeySettingsViewController.swift
//  Pock
//

import Cocoa
import ApplicationServices

internal final class EscapeKeySettingsViewController: NSViewController {

	private struct AppEntry {
		let bundleIdentifier: String
		let displayName: String
		let icon: NSImage
	}

	// MARK: UI Elements
	private let modePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
	private let modeHintLabel = NSTextField(wrappingLabelWithString: "")
	private let widthSegmented = NSSegmentedControl()
	private let appsTitleLabel = NSTextField(labelWithString: "")
	private let tableView = NSTableView()
	private let scrollView = NSScrollView()
	private let emptyLabel = NSTextField(labelWithString: "")
	private let chooseAppsButton = NSButton(title: "", target: nil, action: nil)
	private let addRunningButton = NSButton(title: "", target: nil, action: nil)
	private let removeButton = NSButton(title: "", target: nil, action: nil)
	private let accessibilityLabel = NSTextField(labelWithString: "")
	private let openAccessibilityButton = NSButton(title: "", target: nil, action: nil)

	// MARK: Data
	private var entries: [AppEntry] = []
	private let widthOptions: [Double] = [48, 64, 80]

	// MARK: Overrides
	override var title: String? {
		get { "escape-settings.window.title".localized }
		set { view.window?.title = newValue ?? "" }
	}

	override func loadView() {
		let root = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 470))
		self.view = root
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		buildUI()
		loadPreferences()
		refreshAccessibilityStatus()
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(refreshAccessibilityStatus),
			name: NSApplication.didBecomeActiveNotification,
			object: nil
		)
	}

	override func viewWillAppear() {
		super.viewWillAppear()
		NSApp.activate(ignoringOtherApps: true)
		refreshAccessibilityStatus()
	}

	override func viewWillDisappear() {
		super.viewWillDisappear()
		NSApp.deactivate()
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	// MARK: Build UI
	private func buildUI() {
		let mainStack = NSStackView()
		mainStack.orientation = .vertical
		mainStack.alignment = .leading
		mainStack.spacing = 12
		mainStack.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(mainStack)

		NSLayoutConstraint.activate([
			mainStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
			mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
			mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
			mainStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18)
		])

		// Row 1: Display mode
		let modeLabel = NSTextField(labelWithString: "escape-settings.mode.label".localized)
		modeLabel.font = .systemFont(ofSize: 13, weight: .medium)
		modePopUp.removeAllItems()
		for mode in EscapeKeyMode.allCases {
			modePopUp.addItem(withTitle: mode.title)
		}
		modePopUp.target = self
		modePopUp.action = #selector(modeChanged(_:))

		let modeRow = NSStackView(views: [modeLabel, modePopUp])
		modeRow.orientation = .horizontal
		modeRow.alignment = .centerY
		modeRow.spacing = 8
		modePopUp.setContentHuggingPriority(.defaultLow, for: .horizontal)
		mainStack.addArrangedSubview(modeRow)
		modeRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

		// Hint label
		modeHintLabel.font = .systemFont(ofSize: 11.5)
		modeHintLabel.textColor = .secondaryLabelColor
		modeHintLabel.maximumNumberOfLines = 2
		mainStack.addArrangedSubview(modeHintLabel)
		modeHintLabel.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

		// Row 2: Width
		let widthLabel = NSTextField(labelWithString: "escape-settings.width.label".localized)
		widthLabel.font = .systemFont(ofSize: 13, weight: .medium)
		widthSegmented.segmentCount = 3
		widthSegmented.setLabel("escape-settings.width.narrow".localized, forSegment: 0)
		widthSegmented.setLabel("escape-settings.width.standard".localized, forSegment: 1)
		widthSegmented.setLabel("escape-settings.width.wide".localized, forSegment: 2)
		widthSegmented.trackingMode = .selectOne
		widthSegmented.target = self
		widthSegmented.action = #selector(widthChanged(_:))

		let widthRow = NSStackView(views: [widthLabel, widthSegmented])
		widthRow.orientation = .horizontal
		widthRow.alignment = .centerY
		widthRow.spacing = 8
		mainStack.addArrangedSubview(widthRow)

		// Divider
		let divider1 = NSBox()
		divider1.boxType = .separator
		mainStack.addArrangedSubview(divider1)
		divider1.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

		// Section: App rules list
		appsTitleLabel.stringValue = "escape-settings.apps.title".localized
		appsTitleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
		mainStack.addArrangedSubview(appsTitleLabel)

		// Table view inside scroll view
		let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("AppColumn"))
		column.resizingMask = .autoresizingMask
		tableView.addTableColumn(column)
		tableView.headerView = nil
		tableView.rowHeight = 36
		tableView.allowsMultipleSelection = true
		tableView.usesAlternatingRowBackgroundColors = true
		tableView.delegate = self
		tableView.dataSource = self

		scrollView.documentView = tableView
		scrollView.hasVerticalScroller = true
		scrollView.borderType = .bezelBorder
		scrollView.translatesAutoresizingMaskIntoConstraints = false
		mainStack.addArrangedSubview(scrollView)
		scrollView.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
		scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 190).isActive = true

		// Empty state overlay
		emptyLabel.stringValue = "escape-settings.apps.empty".localized
		emptyLabel.font = .systemFont(ofSize: 12)
		emptyLabel.textColor = .tertiaryLabelColor
		emptyLabel.alignment = .center
		emptyLabel.translatesAutoresizingMaskIntoConstraints = false
		scrollView.addSubview(emptyLabel)
		NSLayoutConstraint.activate([
			emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
			emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor)
		])

		// Action buttons row
		chooseAppsButton.title = "escape-settings.apps.choose".localized
		chooseAppsButton.bezelStyle = .rounded
		chooseAppsButton.target = self
		chooseAppsButton.action = #selector(chooseAppsClicked(_:))

		addRunningButton.title = "escape-settings.apps.add-running".localized
		addRunningButton.bezelStyle = .rounded
		addRunningButton.target = self
		addRunningButton.action = #selector(addRunningClicked(_:))

		removeButton.title = "escape-settings.apps.remove".localized
		removeButton.bezelStyle = .rounded
		removeButton.target = self
		removeButton.action = #selector(removeSelectedClicked(_:))
		removeButton.isEnabled = false

		let spacer = NSView()
		spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

		let buttonsRow = NSStackView(views: [chooseAppsButton, addRunningButton, spacer, removeButton])
		buttonsRow.orientation = .horizontal
		buttonsRow.alignment = .centerY
		buttonsRow.spacing = 8
		mainStack.addArrangedSubview(buttonsRow)
		buttonsRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

		// Divider
		let divider2 = NSBox()
		divider2.boxType = .separator
		mainStack.addArrangedSubview(divider2)
		divider2.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

		// Accessibility status row
		accessibilityLabel.font = .systemFont(ofSize: 12)
		openAccessibilityButton.title = "escape-settings.accessibility.open".localized
		openAccessibilityButton.bezelStyle = .rounded
		openAccessibilityButton.controlSize = .small
		openAccessibilityButton.target = self
		openAccessibilityButton.action = #selector(openAccessibilitySettings(_:))

		let axSpacer = NSView()
		axSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

		let axRow = NSStackView(views: [accessibilityLabel, axSpacer, openAccessibilityButton])
		axRow.orientation = .horizontal
		axRow.alignment = .centerY
		axRow.spacing = 8
		mainStack.addArrangedSubview(axRow)
		axRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
	}

	// MARK: Load & Save
	private func loadPreferences() {
		let mode: EscapeKeyMode = Preferences[.escapeKeyMode]
		if let idx = EscapeKeyMode.allCases.firstIndex(of: mode) {
			modePopUp.selectItem(at: idx)
		}
		updateModeUI(for: mode)

		let savedWidth: Double = Preferences[.escapeKeyWidth]
		if let idx = widthOptions.firstIndex(where: { abs($0 - savedWidth) < 1 }) {
			widthSegmented.selectedSegment = idx
		} else {
			widthSegmented.selectedSegment = 1
		}

		reloadEntries()
	}

	private func reloadEntries() {
		let bundleIds: [String] = Preferences[.escapeKeyApps]
		entries = bundleIds.map { makeEntry(for: $0) }
			.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
		tableView.reloadData()
		emptyLabel.isHidden = !entries.isEmpty
		removeButton.isEnabled = !tableView.selectedRowIndexes.isEmpty
	}

	private func makeEntry(for bundleId: String) -> AppEntry {
		if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
			let name = FileManager.default.displayName(atPath: appURL.path)
				.replacingOccurrences(of: ".app", with: "")
			let icon = NSWorkspace.shared.icon(forFile: appURL.path)
			return AppEntry(bundleIdentifier: bundleId, displayName: name, icon: icon)
		}
		let fallbackIcon = NSWorkspace.shared.icon(forFileType: "app")
		return AppEntry(bundleIdentifier: bundleId, displayName: bundleId, icon: fallbackIcon)
	}

	private func updateModeUI(for mode: EscapeKeyMode) {
		modeHintLabel.stringValue = mode.hint
		let listRelevant = (mode == .onlyInApps || mode == .exceptInApps)
		scrollView.alphaValue = listRelevant ? 1.0 : 0.55
		appsTitleLabel.textColor = listRelevant ? .labelColor : .secondaryLabelColor
		widthSegmented.isEnabled = (mode != .never)
	}

	private func saveApps(_ bundleIds: [String]) {
		let unique = Array(Set(bundleIds)).sorted()
		Preferences[.escapeKeyApps] = unique
		reloadEntries()
		NotificationCenter.default.post(name: .didChangeEscapeKeySettings, object: nil)
	}

	private func addBundleIdentifiers(_ newIds: [String]) {
		var current: [String] = Preferences[.escapeKeyApps]
		for id in newIds where !id.isEmpty && !current.contains(id) {
			current.append(id)
		}
		saveApps(current)
	}

	// MARK: Actions
	@objc private func modeChanged(_ sender: NSPopUpButton) {
		let index = sender.indexOfSelectedItem
		guard index >= 0, index < EscapeKeyMode.allCases.count else { return }
		let mode = EscapeKeyMode.allCases[index]
		Preferences[.escapeKeyMode] = mode
		Preferences[.alwaysShowEscapeKey] = (mode != .never)
		updateModeUI(for: mode)
		NotificationCenter.default.post(name: .didChangeEscapeKeySettings, object: nil)
	}

	@objc private func widthChanged(_ sender: NSSegmentedControl) {
		let idx = sender.selectedSegment
		guard idx >= 0, idx < widthOptions.count else { return }
		Preferences[.escapeKeyWidth] = widthOptions[idx]
		NotificationCenter.default.post(name: .didChangeEscapeKeySettings, object: nil)
	}

	@objc private func chooseAppsClicked(_ sender: NSButton) {
		let panel = NSOpenPanel()
		panel.directoryURL = URL(fileURLWithPath: "/Applications")
		panel.canChooseFiles = true
		panel.canChooseDirectories = false
		panel.allowsMultipleSelection = true
		panel.allowedFileTypes = ["app"]
		panel.beginSheetModal(for: view.window ?? NSApp.mainWindow ?? NSWindow()) { [weak self] response in
			guard response == .OK else { return }
			let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
			self?.addBundleIdentifiers(ids)
		}
	}

	@objc private func addRunningClicked(_ sender: NSButton) {
		let existing = Set(Preferences[.escapeKeyApps] as [String])
		let selfBundleId = Bundle.main.bundleIdentifier
		let running = NSWorkspace.shared.runningApplications
			.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != selfBundleId }
			.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

		let menu = NSMenu()
		if running.isEmpty {
			let emptyItem = NSMenuItem(title: "escape-settings.apps.no-running".localized, action: nil, keyEquivalent: "")
			emptyItem.isEnabled = false
			menu.addItem(emptyItem)
		} else {
			var seen = Set<String>()
			for app in running {
				guard let bundleId = app.bundleIdentifier, !seen.contains(bundleId) else { continue }
				seen.insert(bundleId)
				let title = app.localizedName ?? bundleId
				let item = NSMenuItem(title: title, action: #selector(didSelectRunningApp(_:)), keyEquivalent: "")
				item.target = self
				item.representedObject = bundleId
				if let icon = app.icon?.copy() as? NSImage {
					icon.size = NSSize(width: 16, height: 16)
					item.image = icon
				}
				if existing.contains(bundleId) {
					item.state = .on
					item.isEnabled = false
				}
				menu.addItem(item)
			}
		}
		menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
	}

	@objc private func didSelectRunningApp(_ sender: NSMenuItem) {
		guard let bundleId = sender.representedObject as? String else { return }
		addBundleIdentifiers([bundleId])
	}

	@objc private func removeSelectedClicked(_ sender: NSButton) {
		let selected = tableView.selectedRowIndexes
		guard !selected.isEmpty else { return }
		let toRemove = Set(selected.compactMap { idx -> String? in
			guard idx >= 0, idx < entries.count else { return nil }
			return entries[idx].bundleIdentifier
		})
		let remaining = (Preferences[.escapeKeyApps] as [String]).filter { !toRemove.contains($0) }
		saveApps(remaining)
	}

	@objc private func refreshAccessibilityStatus() {
		let trusted = AXIsProcessTrusted()
		if trusted {
			accessibilityLabel.stringValue = "escape-settings.accessibility.granted".localized
			accessibilityLabel.textColor = .systemGreen
		} else {
			accessibilityLabel.stringValue = "escape-settings.accessibility.missing".localized
			accessibilityLabel.textColor = .systemOrange
		}
	}

	@objc private func openAccessibilitySettings(_ sender: NSButton) {
		if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
			NSWorkspace.shared.open(url)
		}
	}
}

// MARK: NSTableViewDataSource & NSTableViewDelegate
extension EscapeKeySettingsViewController: NSTableViewDataSource, NSTableViewDelegate {

	func numberOfRows(in tableView: NSTableView) -> Int {
		return entries.count
	}

	func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
		guard row >= 0, row < entries.count else { return nil }
		let entry = entries[row]
		let cellId = NSUserInterfaceItemIdentifier("EscapeAppCell")
		let cell: NSTableCellView
		if let reused = tableView.makeView(withIdentifier: cellId, owner: self) as? NSTableCellView {
			cell = reused
		} else {
			cell = NSTableCellView()
			cell.identifier = cellId

			let iconView = NSImageView()
			iconView.translatesAutoresizingMaskIntoConstraints = false
			iconView.imageScaling = .scaleProportionallyUpOrDown

			let nameField = NSTextField(labelWithString: "")
			nameField.font = .systemFont(ofSize: 13, weight: .medium)
			nameField.lineBreakMode = .byTruncatingTail
			nameField.translatesAutoresizingMaskIntoConstraints = false

			let idField = NSTextField(labelWithString: "")
			idField.font = .systemFont(ofSize: 11)
			idField.textColor = .secondaryLabelColor
			idField.lineBreakMode = .byTruncatingTail
			idField.tag = 100
			idField.translatesAutoresizingMaskIntoConstraints = false

			cell.addSubview(iconView)
			cell.addSubview(nameField)
			cell.addSubview(idField)
			cell.imageView = iconView
			cell.textField = nameField

			NSLayoutConstraint.activate([
				iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
				iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
				iconView.widthAnchor.constraint(equalToConstant: 24),
				iconView.heightAnchor.constraint(equalToConstant: 24),

				nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
				nameField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
				nameField.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),

				idField.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
				idField.trailingAnchor.constraint(equalTo: nameField.trailingAnchor),
				idField.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 1)
			])
		}

		cell.imageView?.image = entry.icon
		cell.textField?.stringValue = entry.displayName
		(cell.viewWithTag(100) as? NSTextField)?.stringValue = entry.bundleIdentifier
		return cell
	}

	func tableViewSelectionDidChange(_ notification: Notification) {
		removeButton.isEnabled = !tableView.selectedRowIndexes.isEmpty
	}
}
