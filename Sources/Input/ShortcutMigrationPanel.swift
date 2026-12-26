import AppKit

private final class ShortcutPanelContent: NSView {
	override var isFlipped: Bool { true }

	@discardableResult
	func text(_ string: String, y: CGFloat, size: CGFloat = 13, weight: NSFont.Weight = .regular,
			  color: NSColor = .labelColor, leading: CGFloat? = nil) -> NSTextField {
		let label = NSTextField(wrappingLabelWithString: string)
		label.font = .systemFont(ofSize: size, weight: weight)
		label.textColor = color
		label.alignment = leading == nil ? .center : .natural
		let width = bounds.width - (leading ?? 10) - 10
		let height = ceil(label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)).height)
		label.frame = NSRect(x: leading ?? 10, y: y, width: width, height: height)
		addSubview(label)
		return label
	}
}

private final class ShortcutCarryGroup: NSView {
	override var isFlipped: Bool { true }

	override func draw(_ dirtyRect: NSRect) {
		NSColor.labelColor.withAlphaComponent(0.05).setFill()
		NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
	}
}

// A multiline caption belongs to the entire radio button, including its hit area.
private final class ShortcutRadioCaption: NSTextField {
	override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class ShortcutKeycap: NSView {
	let name: String

	init(_ name: String) {
		self.name = name
		super.init(frame: .zero)
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) { fatalError() }

	override func draw(_ dirtyRect: NSRect) {
		let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
		NSColor.controlBackgroundColor.setFill()
		path.fill()
		NSColor.labelColor.withAlphaComponent(0.16).setStroke()
		path.stroke()
		let label = NSAttributedString(string: name, attributes: [
			.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor])
		let size = label.size()
		label.draw(at: NSPoint(x: round((bounds.width - size.width) / 2), y: round((bounds.height - size.height) / 2)))
	}
}

// The same choice runs app-modally on update and as a draft inside Settings.
final class ShortcutMigrationPanel: NSPanel {
	private let plan: Keymap.Merge
	private let catalog: InputCatalog
	private let list = ShortcutPanelContent()
	private let table = ShortcutPanelContent()
	private let scroll = NSScrollView()
	private let apply = NSButton()
	private let cancelButton: NSButton?
	private let group = ShortcutCarryGroup()
	private let carry = NSButton(checkboxWithTitle: inputString("CarryOver"), target: nil, action: nil)
	private let conflicts = ShortcutPanelContent()
	private var replacing = Set<ShortcutKey>()
	private var hint: NSTextField?

	var decision: Keymap.Decision {
		plan.customized && carry.state == .on ? .carryOver(replacing: replacing) : .useDefaults
	}

	init(plan: Keymap.Merge, catalog: InputCatalog, inSettings: Bool) {
		self.plan = plan
		self.catalog = catalog
		cancelButton = inSettings ? NSButton() : nil
		let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 960, height: 720)
		let width = min(plan.conflicts.isEmpty ? 532 : 564, screen.width - 32)
		super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: 440),
				   styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
		identifier = .init("shortcutMigration")
		isReleasedWhenClosed = false
		isRestorable = false
		worksWhenModal = true
		hidesOnDeactivate = false
		isMovableByWindowBackground = !inSettings
		titleVisibility = .hidden
		titlebarAppearsTransparent = true
		title = inputString(inSettings ? "ApplyHeading" : "UpdateHeading")
		let body = ShortcutPanelContent(frame: NSRect(x: 0, y: 0, width: width, height: 440))
		contentView = body
		let column = width - 48
		list.setFrameSize(NSSize(width: column, height: 0))
		let standard = InputProfile(plan.standard)
		let pairs = ShortcutPair.pairs(profile: standard, mode: .fitScreen, physical: Array("wasd".utf16))
		for arrows in [false, true] {
			let diagram = ShortcutCluster(pairs: pairs, arrows: arrows)
			diagram.frame = NSRect(x: width / 2 + (arrows ? 22 : -116), y: 25, width: 94, height: 56)
			body.addSubview(diagram)
		}
		body.text("=", y: 48, size: 16, weight: .medium, color: .secondaryLabelColor)
		var y = body.text(title, y: 96, size: 19, weight: .semibold).frame.maxY
		y = body.text(inputString("UpdateMovement"), y: y + 6).frame.maxY
		if plan.customized {
			group.identifier = .init("migration.customizations")
			group.setAccessibilityRole(.group)
			group.setFrameSize(NSSize(width: column, height: 0))
			carry.identifier = .init("migration.carry")
			carry.target = self
			carry.action = #selector(toggleCarry)
			carry.state = .on
			carry.font = .systemFont(ofSize: 13, weight: .semibold)
			carry.sizeToFit()
			carry.setFrameOrigin(NSPoint(x: 14, y: 12))
			group.addSubview(carry)
			conflicts.setFrameSize(NSSize(width: column, height: 0))
			let h = addConflicts(to: conflicts)
			conflicts.frame = NSRect(x: 0, y: carry.frame.maxY + 4, width: column, height: h)
			group.addSubview(conflicts)
			list.addSubview(group)
		}
		list.addSubview(table)
		scroll.frame = NSRect(x: 24, y: y + 17, width: column, height: 0)
		scroll.borderType = .noBorder
		scroll.drawsBackground = false
		scroll.scrollerStyle = .overlay
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true
		scroll.documentView = list
		body.addSubview(scroll)

		apply.title = inputString(inSettings ? "UseNew" : "Migrate")
		apply.identifier = .init("migration.apply")
		cancelButton?.title = inputString("Cancel")
		cancelButton?.identifier = .init("migration.keep")
		cancelButton?.keyEquivalent = "\u{1b}"
		cancelButton?.action = #selector(cancelOperation(_:))
		apply.action = #selector(confirmMigration)
		for button in [cancelButton, apply].compactMap({ $0 }) {
			button.bezelStyle = .rounded
			button.target = self
			button.sizeToFit()
			body.addSubview(button)
		}
		if !inSettings { apply.setFrameSize(NSSize(width: max(152, apply.frame.width + 20), height: apply.frame.height)) }
		defaultButtonCell = apply.cell as? NSButtonCell
		apply.keyEquivalent = "\r"
		initialFirstResponder = apply
		hint = body.text(inputString(inSettings ? "UpdateSaveHint" : "UpdateRestoreHint"),
						 y: 0, size: 12, color: .secondaryLabelColor)
		updateComparison()
		list.scroll(.zero)
		if !inSettings { center() }
	}

	@objc private func toggleCarry() {
		// Hiding the rows must not discard a draft choice when the user compares both options.
		updateComparison()
		list.scroll(.zero)
	}

	private func updateComparison() {
		guard let body = contentView, let hint else { return }
		let proposed = plan.bindings(for: decision)
		let showConflicts = decision != .useDefaults && !plan.conflicts.isEmpty
		conflicts.isHidden = !showConflicts
		if plan.customized {
			let height = showConflicts ? conflicts.frame.maxY : carry.frame.maxY + 12
			group.setFrameSize(NSSize(width: list.frame.width, height: height))
		}
		table.setFrameOrigin(NSPoint(x: 0, y: plan.customized ? group.frame.maxY + 11 : 0))
		let displayed = showConflicts ? plan.conflicts.flatMap { conflict in
			conflict.choices.keys.map { Keymap.Slot($0, conflict.key) }
		} : []
		let changes = ShortcutChanges(previous: plan.original, standard: proposed, catalog: catalog,
									  choices: Set(displayed), customizations: plan.customizations)
		let width = list.frame.width
		table.subviews = []
		if changes.rows.isEmpty { table.setFrameSize(.zero) }
		else { changes.populate(table, width: width, compact: true) }
		let end = changes.rows.isEmpty ? group.frame.maxY : table.frame.maxY
		list.setFrameSize(NSSize(width: width, height: end))

		let footer = hint.frame.height + 79
		let available = (screen ?? NSScreen.main)?.visibleFrame.height ?? 720
		let maxListHeight = max(100, available - 70 - scroll.frame.minY - footer)
		scroll.setFrameSize(NSSize(width: width, height: min(list.frame.height, maxListHeight)))
		hint.setFrameOrigin(NSPoint(x: 10, y: scroll.frame.maxY + 12))
		let height = ceil(scroll.frame.maxY + footer)
		if body.frame.height != height { setContentSize(NSSize(width: body.frame.width, height: height)) }
		let leading = cancelButton.map { $0.frame.width + 8 } ?? 0
		let x = round((body.frame.width - apply.frame.width - leading) / 2)
		cancelButton?.setFrameOrigin(NSPoint(x: x, y: height - 53))
		apply.setFrameOrigin(NSPoint(x: x + leading, y: height - 53))
	}

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		// Only the settings sheet can be dismissed with Escape.
		if cancelButton == nil, event.charactersIgnoringModifiers == "\u{1b}",
		   event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
			return true
		}
		return super.performKeyEquivalent(with: event)
	}

	override func cancelOperation(_ sender: Any?) {
		sheetParent?.endSheet(self, returnCode: .cancel)
	}

	private func conflictTitle(_ conflict: Keymap.Conflict, useStandard: Bool) -> NSAttributedString {
		var groups: [(name: String, modes: [String])] = []
		for mode in ViewerMode.allCases {
			guard let choice = conflict.change(in: mode) else { continue }
			let match = useStandard ? choice.standard : choice.current
			let name = match.map { catalog.displayName($0.action, value: $0.value) + ($0.reverses ? " ⇄" : "") }
				?? inputString("Unassigned")
			if groups.last?.name != name { groups.append((name, [])) }
			groups[groups.count - 1].modes.append(InputCatalog.modeNames[Int(mode.rawValue)])
		}
		let title = NSMutableAttributedString()
		for group in groups {
			if title.length > 0 { title.append(NSAttributedString(string: "\n")) }
			if group.modes.count < ViewerMode.allCases.count {
				let remaining = groups.count == 2 && groups[0].modes.count == 1 && group.modes.count == ViewerMode.allCases.count - 1
				let scope = remaining ? inputString("OtherModes") : group.modes.joined(separator: " / ")
				title.append(NSAttributedString(string: scope + "\n", attributes: [
					.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: NSColor.secondaryLabelColor]))
			}
			title.append(NSAttributedString(string: group.name, attributes: [
				.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor]))
		}
		return title
	}

	private func addConflicts(to list: ShortcutPanelContent) -> CGFloat {
		guard !plan.conflicts.isEmpty else { return 0 }
		let width = list.bounds.width
		let inset: CGFloat = 14
		let instruction = list.text(inputString("UpdateConflicts"), y: 0, size: 12,
									color: .secondaryLabelColor, leading: inset + 20)
		let headingY = instruction.frame.maxY + 12
		let keyFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
		let widestKey = plan.conflicts.map { ceil(($0.key.label as NSString).size(withAttributes: [.font: keyFont]).width) }.max() ?? 0
		let keyWidth = max(42, widestKey + 25)
		let start = inset + keyWidth
		let column = floor((width - start - inset) / 2)
		let headings = [inputString("ExistingCustomizations"), inputString("NewLayout")]
		for (i, heading) in headings.enumerated() {
			let label = NSTextField(labelWithString: heading)
			label.textColor = .secondaryLabelColor
			label.font = .systemFont(ofSize: 11.5, weight: .medium)
			label.frame = NSRect(x: start + column * CGFloat(i), y: headingY, width: column - 6, height: 16)
			list.addSubview(label)
		}
		var y = headingY + 21
		for (index, conflict) in plan.conflicts.enumerated() {
			// Group by key so choosing an inherited shortcut cannot accidentally
			// leave its scrolling override active in another display mode.
			let row = NSView()
			row.setAccessibilityRole(.group)
			row.setAccessibilityLabel(conflict.key.label)
			let key = ShortcutKeycap(conflict.key.label)
			row.addSubview(key)
			var options: [(NSButton, NSTextField)] = []
			var height: CGFloat = 39
			let line = NSBox(frame: NSRect(x: inset, y: y, width: width - 2 * inset, height: 1))
			line.boxType = .custom
			line.borderWidth = 0
			line.fillColor = .separatorColor
			list.addSubview(line)
			y += 1
			for i in 0...1 {
				let title = conflictTitle(conflict, useStandard: i == 1)
				let button = NSButton(radioButtonWithTitle: " ", target: self, action: #selector(selectConflict(_:)))
				button.alignment = .left
				button.identifier = .init("migration.option.\(index).\(i)")
				button.tag = index * 2 + i
				button.state = i == 0 ? .on : .off
				button.setAccessibilityLabel([conflict.key.label, headings[i], title.string].joined(separator: "  "))
				let caption = ShortcutRadioCaption(wrappingLabelWithString: "")
				caption.attributedStringValue = title
				caption.setAccessibilityElement(false)
				let bounds = NSRect(x: 0, y: 0, width: column - 23, height: 1000)
				let h = ceil(caption.cell!.cellSize(forBounds: bounds).height)
				caption.frame = NSRect(x: 19, y: 0, width: bounds.width, height: h)
				height = max(height, h + 14)
				button.addSubview(caption)
				row.addSubview(button)
				options.append((button, caption))
			}
			key.frame = NSRect(x: inset + 1, y: floor((height - 23) / 2), width: keyWidth - 16, height: 23)
			for (i, option) in options.enumerated() {
				let (button, caption) = option
				button.frame = NSRect(x: start + CGFloat(i) * column, y: 2, width: column - 3, height: height - 4)
				caption.frame.origin.y = floor((button.frame.height - caption.frame.height) / 2)
			}
			row.frame = NSRect(x: 0, y: y, width: width, height: height)
			list.addSubview(row)
			y += height
		}
		return y + 5
	}

	@objc private func selectConflict(_ button: NSButton) {
		let key = plan.conflicts[button.tag / 2].key
		if button.tag % 2 == 1 { replacing.insert(key) }
		else { replacing.remove(key) }
		updateComparison()
	}

	@objc private func confirmMigration() {
		if let sheetParent { sheetParent.endSheet(self, returnCode: .OK) }
		else if NSApp.modalWindow === self { NSApp.stopModal(withCode: .OK) }
	}
}

extension ShortcutMigration {
	@MainActor @objc(presentWithMenu:defaults:)
	func present(menu: NSMenu, defaults: UserDefaults) {
		let panel = ShortcutMigrationPanel(plan: plan, catalog: InputCatalog(menu: menu, domain: .key), inSettings: false)
		let response = NSApp.runModal(for: panel)
		panel.orderOut(nil)
		guard response == .OK else { return }
		if !choose(panel.decision, in: defaults) {
			let alert = NSAlert()
			alert.messageText = inputString("UpdateFailed")
			if KeymapStore(defaults).hasPendingWrite { alert.informativeText = inputString("UpdateRetry") }
			alert.runModal()
		}
	}
}
