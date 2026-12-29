import AppKit

@objc final class InputPreferencesView: NSView, NSSearchFieldDelegate {
	private var editor: InputBindingEditor!
	private var factory: BindingArrays = [:]
	private var transition: ShortcutMigrationPanel?
	private var cancelRemote: (() -> Void)?
	private var keys: InputCatalog!
	private var mouse: InputCatalog!
	private var catalog: InputCatalog { device == .mouse ? mouse : keys }
	private var sheet: InputBindingSheet?
	private var device: InputDevice = .keyboard
	private let devices = NSSegmentedControl(labels: [inputString("Keyboard"), inputString("Mouse"), "Apple Remote"],
											 trackingMode: .selectOne, target: nil, action: nil)
	private let modes = NSSegmentedControl(labels: InputCatalog.modeLabels, trackingMode: .selectOne, target: nil, action: nil)
	private let heading = NSTextField(labelWithString: "")
	private let search = NSSearchField()
	private let legend = NSTextField(labelWithString: "")
	private let reset = NSButton()
	private let restore = NSButton()
	private let scroll = NSScrollView()
	private let list = InputShortcutList()
	private var footer: [NSView] = []
	private var mode: ViewerMode { ViewerMode(rawValue: Int32(modes.selectedSegment)) ?? .fitScreen }
	private var selectedLayer: BindingLayer { BindingLayer.resolve(for: device == .mouse ? .click : .keyboard, viewerMode: mode) }

	@objc func configure(_ editor: InputBindingEditor, keys: NSMenu, mouse: NSMenu,
						 scroll popup: NSPopUpButton, wheel: NSSlider, cancelRemote: @escaping () -> Void) {
		self.editor = editor
		self.cancelRemote = cancelRemote
		self.keys = InputCatalog(menu: keys, domain: .key)
		self.mouse = InputCatalog(menu: mouse, domain: .mouse)
		autoresizingMask = [.width, .height]
		devices.identifier = .init("devices")
		modes.identifier = .init("modes")
		modes.setAccessibilityLabel(inputString("DisplayMode"))
		for control in [devices, modes] {
			control.target = self
			control.action = #selector(selectPane(_:))
			control.controlSize = .regular
			control.selectedSegment = 0
			control.segmentDistribution = .fill
			control.font = .systemFont(ofSize: NSFont.systemFontSize)
			addSubview(control)
		}
		heading.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
		legend.font = .systemFont(ofSize: 11)
		legend.textColor = .secondaryLabelColor
		search.identifier = .init("search")
		search.delegate = self
		search.controlSize = .regular
		search.font = .systemFont(ofSize: NSFont.systemFontSize)
		reset.identifier = .init("reset")
		restore.identifier = .init("restore")
		for button in [restore, reset] {
			button.bezelStyle = .rounded
			button.controlSize = .regular
			button.font = .systemFont(ofSize: NSFont.systemFontSize)
			button.target = self
			button.action = #selector(confirmReset(_:))
		}
		scroll.hasVerticalScroller = true
		scroll.borderType = .bezelBorder
		scroll.documentView = list
		scroll.contentView.postsBoundsChangedNotifications = true
		scroll.contentView.postsFrameChangedNotifications = true
		for view in [heading, search, legend, reset, restore, scroll] as [NSView] { addSubview(view) }
		func footerLabel(_ key: String) -> NSTextField {
			let format = NSLocalizedString("Settings.LabelFormat", comment: "Setting label followed by a colon")
			let label = NSTextField(labelWithString: String(format: format, inputString(key)))
			label.alignment = .right
			return label
		}
		popup.controlSize = .regular
		popup.font = .systemFont(ofSize: NSFont.systemFontSize)
		footer = [footerLabel("Scroll"), popup, footerLabel("Sensitivity"), wheel]
		for view in footer { view.translatesAutoresizingMaskIntoConstraints = true; addSubview(view) }
		NotificationCenter.default.addObserver(self, selector: #selector(clipResized),
			name: NSView.frameDidChangeNotification, object: scroll.contentView)
		NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
			name: NSView.boundsDidChangeNotification, object: scroll.contentView)
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged),
			name: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil)
	}

	@objc func start(_ factory: BindingArrays, defaults: UserDefaults) {
		self.factory = factory
		editor.loadHistory(defaults, factory: factory)
		selectPane(devices)
	}

	@objc private func keyboardChanged() {
		guard device == .keyboard, sheet == nil, editor?.profile != nil else { return }
		let anchor = list.anchor()
		rebuild()
		list.restore(anchor)
	}

	@objc func finish() {
		if let transition { transition.sheetParent?.endSheet(transition, returnCode: .cancel) }
		transition = nil
		sheet?.dismiss()
		sheet = nil
		list.clear(columns: [])
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		if window == nil { sheet?.dismiss() }
	}

	@objc private func selectPane(_ sender: NSSegmentedControl) {
		guard sheet == nil else { return }
		let anchor = sender === modes ? list.anchor() : nil
		if sender === devices {
			search.stringValue = ""
			device = [InputDevice.keyboard, .mouse, .remote][devices.selectedSegment]
			let old = modes.selectedSegment
			modes.segmentCount = device == .mouse ? 3 : 4
			modes.selectedSegment = min(max(0, old), modes.segmentCount - 1)
			for i in 0..<modes.segmentCount {
				modes.setLabel(InputCatalog.modeLabels[i] + "  " + InputReference.modes[i].key, forSegment: i)
				modes.setWidth(0, forSegment: i)
			}
		}
		modes.isHidden = device == .remote
		footer.forEach { $0.isHidden = device != .mouse }
		heading.stringValue = inputString(device == .remote ? "RemoteButtons" : "Shortcuts")
		search.placeholderString = inputString(device == .keyboard ? "Search" : "SearchInput")
		search.setAccessibilityLabel(search.placeholderString)
		legend.isHidden = device == .remote
		if device == .mouse {
			legend.stringValue = inputString("MouseScope")
		} else {
			let scope = mode == .fitWidth ? inputString("Specific")
				: String(format: inputString("SharedWith"), InputCatalog.modeNames[mode == .actualSize ? 3 : 2])
			legend.stringValue = inputString("ReverseLegend") + (selectedLayer == .base ? "" : "     ● " + scope)
		}
		reset.title = inputString(device == .keyboard ? "ResetShortcuts" : "ResetAssignments")
		updateRestore()
		rebuild()
		list.restore(anchor)
	}

	private func updateRestore() {
		restore.title = inputString(editor.history?.usingPrevious == true ? "ApplyUpdate" : "RestorePrevious")
		restore.isHidden = device != .keyboard || editor.history == nil
		needsLayout = true
		layoutSubtreeIfNeeded()
	}

	override func layout() {
		super.layout()
		let inset: CGFloat = 6
		let width = max(1, bounds.width - 2 * inset)
		var top = bounds.height - 40
		devices.frame = NSRect(x: inset, y: top, width: width, height: 25)
		top -= 33
		let fieldWidth = min(245, floor(width * 0.45))
		heading.frame = NSRect(x: inset, y: top + 3, width: width - fieldWidth - 8, height: 18)
		search.frame = NSRect(x: inset + width - fieldWidth, y: top, width: fieldWidth, height: 24)
		if !modes.isHidden {
			top -= 33
			modes.frame = NSRect(x: inset, y: top, width: width, height: 25)
		}
		let bottom: CGFloat = device == .mouse ? 81 : 10
		let buttonHeight = ceil(reset.intrinsicContentSize.height)
		var right = inset + width
		for button in [reset, restore] where !button.isHidden {
			let buttonWidth = ceil(button.intrinsicContentSize.width) + 4
			button.frame = NSRect(x: right - buttonWidth, y: bottom, width: buttonWidth, height: buttonHeight)
			right = button.frame.minX - 8
		}
		let legendWidth = max(0, right - inset)
		let extraLine = !legend.isHidden && legend.intrinsicContentSize.width > legendWidth
		let legendHeight = ceil(legend.intrinsicContentSize.height)
		let legendY = extraLine ? reset.frame.maxY + 4 : round(reset.frame.midY - legendHeight / 2)
		legend.frame = NSRect(x: inset, y: legendY, width: extraLine ? width : legendWidth, height: legendHeight)
		legend.toolTip = legend.stringValue
		let listBottom = (extraLine ? legend.frame.maxY : reset.frame.maxY) + 6
		scroll.frame = NSRect(x: inset, y: listBottom, width: width, height: max(0, top - listBottom - 7))
		clipResized()
		guard device == .mouse else { return }
		let labelWidth = ceil(max(footer[0].intrinsicContentSize.width, footer[2].intrinsicContentSize.width)) + 4
		let controlWidth = max(1, min(300, width - labelWidth - 8))
		let left = floor((bounds.width - labelWidth - 8 - controlWidth) / 2)
		for (i, view) in footer.enumerated() {
			let label = i % 2 == 0
			view.frame = NSRect(x: label ? left : left + labelWidth + 8, y: (i < 2 ? 46 : 14) - (label ? 0 : 4),
								width: label ? labelWidth : controlWidth, height: label ? 18 : 26)
		}
	}

	@objc private func clipResized() { list.reflow(size: scroll.contentSize) }
	@objc private func scrolled() { list.pinHeadings() }

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		guard let window, window.attachedSheet == nil, !isHiddenOrHasHiddenAncestor,
			  event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
			  event.charactersIgnoringModifiers?.lowercased() == "f" else {
			return super.performKeyEquivalent(with: event)
		}
		search.selectText(nil)
		return true
	}

	func controlTextDidChange(_ notification: Notification) {
		rebuild()
		list.restore(nil)
	}

	func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
		if commandSelector == #selector(NSResponder.moveDown(_:)) || commandSelector == #selector(NSResponder.insertNewline(_:)) {
			list.focusFirst()
			return true
		}
		return false
	}

	private func rebuild() {
		guard let profile = editor.profile else { return }
		let query = InputSearch(search.stringValue, device: device)
		let headers = device == .keyboard ? ["Characters", "Arrows", "Other"].map(inputString) : []
		list.clear(columns: headers)
		if device == .remote {
			showRemote(profile, query: query)
		} else {
			showActions(profile, query: query, headers: headers)
		}
		list.finish()
		clipResized()
	}

	private func showActions(_ profile: InputProfile, query: InputSearch, headers: [String]) {
		let layer = selectedLayer
		let entries = profile.displayedEntries(device, layer: layer)
		let byCode = Dictionary(grouping: entries, by: { $0.spec.code })
		let domain = catalog.domain
		let pairs = device == .keyboard && query.isEmpty ? ShortcutPair.pairs(profile: profile, mode: mode) : []
		for section in InputSection.sections(for: domain, layer: layer) {
			let title = inputString(section.name)
			let showAll = query.matches(title)
			var started = false
			func header() {
				if !started {
					list.beginSection(title, pairs: section.name == "Navigation" ? pairs : [])
					started = true
				}
			}
			func reference(_ ref: InputReference, related: Bool = false) {
				guard showAll || related || query.matches(ref.title) || query.matchesKey(ref.key)
					|| ref.aliases.contains(where: query.matches) || query.matches(inputString("Fixed")) else { return }
				header()
				var cols = [[NSView]](repeating: [], count: 3)
				cols[ref.column.rawValue].append(fixedLabel(ref.key, action: ref.title))
				list.append(ref.title, columns: cols)
			}
			for code in section.codes(domain) {
				let values = byCode[code] ?? []
				guard !values.isEmpty || ActionSpec(domain: domain, fields: ["action": code]).allowedNewLayers.contains(layer) else { continue }
				let groups = Dictionary(grouping: values, by: { $0.group.value })
				let sorted: [Double?] = groups.isEmpty ? [nil] : groups.keys.sorted { ($0 ?? 0) < ($1 ?? 0) }
				for value in sorted {
					let name = catalog.displayName(code, value: value)
					let all = groups[value] ?? []
					let fixed = InputReference.fixedShortcuts(for: code, device: device)
					let match = showAll || query.matches(name) || query.matches(catalog.displayName(code))
						|| (all.isEmpty && fixed.isEmpty && query.matches(inputString("Unassigned")))
					var cols = [[NSView]](repeating: [], count: device == .keyboard ? 3 : 1)
					for key in fixed where match || query.matchesKey(key) || query.matches(inputString("Fixed")) {
						cols[0].append(fixedLabel(key, action: name))
					}
					let sortedKeys = device == .keyboard ? all.sorted {
						(ShortcutKey($0.trigger)?.displayRank ?? 6) < (ShortcutKey($1.trigger)?.displayRank ?? 6)
					} : all
					for entry in sortedKeys {
						let col = device == .keyboard ? InputKeyColumn(entry.trigger).rawValue : 0
						guard match || query.matchesKey(InputCatalog.triggerName(entry))
							|| (device == .keyboard && query.matches(headers[col]))
							|| (entry.switchAction && query.matches(inputString("Reverse")))
							|| (entry.layer != layer && query.matches(inputString("Inherited"))) else { continue }
						let button = bindingButton(entry, layer: layer, profile: profile)
						if let key = ShortcutKey(entry.trigger), let pair = pairs.first(where: { $0.contains(key) }),
						   entry.winner(in: profile, at: layer)?.id == entry.id {
							button.pairIndex = pair.index
						}
						cols[col].append(button)
					}
					guard match || !cols.allSatisfy(\.isEmpty) else { continue }
					header()
					var preset: BindingFields = ["action": code]
					preset["value"] = all.first?.fields["value"]
					let add = addButton(name, id: "add.\(code)" + (value.map { ".\($0)" } ?? ""), layer: layer, preset: preset)
					list.append(name, columns: cols, add: add, code: code)
				}
				if device == .keyboard && code == InputReference.modeCycleAction {
					// Only a working cycle shortcut should reveal its direct choices.
					let cycleKeyMatch = !showAll && values.contains { entry in
						query.matchesKey(InputCatalog.triggerName(entry)) && entry.winner(in: profile, at: layer)?.id == entry.id
					}
					for ref in InputReference.modes { reference(ref, related: cycleKeyMatch) }
				}
			}
			if device == .keyboard && section.name == "Hierarchy" { reference(.parent) }
		}
		let unknown = entries.filter { catalog.names[$0.spec.code] == nil }
		var shownUnknown = false
		for entry in unknown where query.matches(catalog.title(entry)) || query.matchesKey(InputCatalog.triggerName(entry)) {
			if !shownUnknown { list.beginSection(inputString("Unknown")); shownUnknown = true }
			var cols = [[NSView]](repeating: [], count: device == .keyboard ? 3 : 1)
			cols[device == .keyboard ? InputKeyColumn(entry.trigger).rawValue : 0].append(bindingButton(entry, layer: layer, profile: profile))
			list.append(catalog.title(entry), columns: cols)
		}
	}

	private func showRemote(_ profile: InputProfile, query: InputSearch) {
		let entries = BindingLayer.allCases.flatMap { profile.entries(.key, $0) }.filter { $0.device == .remote }
		for (i, code) in InputCatalog.remoteCodes.enumerated() {
			let label = inputString(InputCatalog.remoteNames[i])
			var buttons: [NSView] = []
			for target in BindingLayer.allCases {
				let matches = entries.filter { $0.layer == target && $0.lookup.code == code }
				if matches.isEmpty && query.matches(label) {
					let add = addButton(label, id: "add.\(target.rawValue).\(code)", layer: target, preset: InputCatalog.remoteFields(i))
					add.title = "＋ " + inputString("Layer\(target.rawValue)")
					add.isBordered = true
					buttons.append(add)
				}
				for entry in matches where query.matches(label) || query.matches(catalog.title(entry)) {
					buttons.append(bindingButton(entry, layer: target, profile: profile))
				}
			}
			if !buttons.isEmpty { list.append(label, columns: [buttons]) }
		}
		for entry in entries where !InputCatalog.remoteCodes.contains(entry.lookup.code)
			&& (query.matches(InputCatalog.triggerName(entry)) || query.matches(catalog.title(entry))) {
			list.append(InputCatalog.triggerName(entry), columns: [[bindingButton(entry, layer: entry.layer, profile: profile)]])
		}
	}

	private func fixedLabel(_ key: String, action: String) -> NSTextField {
		let label = NSTextField(labelWithString: key)
		label.font = .systemFont(ofSize: NSFont.systemFontSize)
		label.alignment = .center
		label.identifier = .init("fixed." + key)
		label.toolTip = action + " · " + inputString("Fixed")
		label.setAccessibilityLabel(action + " " + key + " " + inputString("Fixed"))
		if #available(macOS 11, *), let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) {
			let attachment = NSTextAttachment()
			attachment.image = lock
			attachment.bounds = NSRect(x: 0, y: 0, width: 9, height: 11)
			let text = NSMutableAttributedString(string: key + "  ")
			text.append(NSAttributedString(attachment: attachment))
			label.attributedStringValue = text
		} else {
			label.stringValue += " 🔒"
		}
		return label
	}

	private func bindingButton(_ entry: BindingEntry, layer: BindingLayer, profile: InputProfile) -> InputButton {
		let active = entry.winner(in: profile, at: layer)?.id == entry.id
		let title = catalog.title(entry)
		let name = InputCatalog.triggerName(entry)
		let local = layer != .base && entry.layer == layer && device != .remote
		let inherited = entry.layer != layer
		var text = device == .remote ? inputString("Layer\(entry.layer.rawValue)") + " · " + title : name
		if entry.switchAction && entry.spec.supportsDirectionReverse { text += " ⇄" }
		if entry.spec.supportsSideSplit { text += " ◧" }
		if !active || !entry.spec.allowsNew(entry.trigger, layer: layer) { text += " ⚠︎" }
		let id = "binding.\(entry.layer.rawValue).\(entry.lookup.code).\(entry.lookup.modifier)"
		let button = InputButton(text, id: id) { [weak self] in
			self?.open(entry, layer: layer, origin: id)
		}
		button.entryID = entry.id
		if local {
			button.bezelColor = .controlAccentColor
			button.title = "● " + text
		}
		let info = [title, name, inherited ? inputString("Inherited") : "", active ? "" : inputString("Shadowed"),
					entry.switchAction ? inputString("Reverse") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
		button.toolTip = info
		button.setAccessibilityLabel(info)
		return button
	}

	private func addButton(_ name: String, id: String, layer: BindingLayer, preset: BindingFields) -> InputButton {
		let button = InputButton("＋", id: id) { [weak self] in
			self?.open(nil, layer: layer, origin: id, preset: preset)
		}
		button.font = .systemFont(ofSize: 14)
		button.isBordered = false
		button.toolTip = inputString("Add") + " · " + name
		button.setAccessibilityLabel(button.toolTip)
		return button
	}

	private func open(_ source: BindingEntry?, layer: BindingLayer, origin: String, preset: BindingFields = [:]) {
		guard let parent = window, parent.attachedSheet == nil, sheet == nil else { return }
		let panel = InputBindingSheet(editor: editor, device: device, catalog: catalog, mode: mode,
			layer: layer, source: source, preset: preset, cancelRemote: cancelRemote)
		sheet = panel
		parent.beginSheet(panel) { [weak self, weak panel] response in
			guard let self, let panel, self.sheet === panel else { return }
			self.sheet = nil
			if response == .OK {
				self.rebuild()
				self.list.focus(entry: panel.editedID, fallback: .init(origin))
			} else {
				self.list.focus(entry: source?.id, fallback: .init(origin))
			}
		}
	}

	@objc private func confirmReset(_ sender: NSButton) {
		guard let parent = window, parent.attachedSheet == nil else { return }
		let restoring = sender === restore
		if restoring, let history = editor.history, history.usingPrevious {
			guard let plan = editor.migrationPlan(factory: factory) else {
				let alert = NSAlert()
				alert.messageText = inputString("UpdateUnavailable")
				alert.beginSheetModal(for: parent)
				return
			}
			let panel = ShortcutMigrationPanel(plan: plan, catalog: keys, inSettings: true)
			transition = panel
			parent.beginSheet(panel) { [weak self, weak panel] response in
				guard let self, let panel, self.transition === panel else { return }
				self.transition = nil
				guard response == .OK else { return }
				self.editor.apply(plan, decision: panel.decision)
				self.refreshKeyboard()
			}
			return
		}
		let alert = NSAlert()
		let name = devices.label(forSegment: devices.selectedSegment) ?? ""
		alert.messageText = restoring ? inputString("RestoreConfirm") : device == .keyboard ? inputString("ResetShortcutsConfirm")
			: String(format: inputString("ResetConfirm"), name)
		alert.informativeText = inputString(restoring ? "RestoreScope" : "ResetScope")
		alert.addButton(withTitle: inputString(restoring ? "RestoreKeyboard" : "Reset"))
		alert.addButton(withTitle: inputString("Cancel")).keyEquivalent = "\u{1b}"
		(alert.window as? NSPanel)?.worksWhenModal = true
		alert.beginSheetModal(for: parent) { [weak self] response in
			guard response == .alertFirstButtonReturn, let self else { return }
			if restoring { self.editor.restoreKeyboard() }
			else { self.editor.reset(self.device, defaults: self.factory) }
			self.refreshKeyboard()
		}
	}

	private func refreshKeyboard() {
		updateRestore()
		rebuild()
		list.restore(nil)
	}

	@objc var recordingRemote: Bool { sheet?.recordingRemote == true }
	@objc func recordRemote(_ text: String) { sheet?.recordRemote(text) }
}
