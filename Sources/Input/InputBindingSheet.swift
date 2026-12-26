import AppKit

private final class InputSheetContent: NSView {
	override var isFlipped: Bool { true }
}

// Only this panel can receive a new trigger. Opening the sheet, changing a
// parameter and editing a binding are all independent of capture.
final class InputBindingSheet: NSPanel, NSTextFieldDelegate {
	private let editor: InputBindingEditor
	private let device: InputDevice
	private let catalog: InputCatalog
	private let mode: ViewerMode
	private let layer: BindingLayer
	private let source: BindingEntry?
	private let cancelRemote: (() -> Void)?
	private var fields: BindingFields
	private var initialText = ""
	private var conflicts: [BindingEntry] = []
	private var monitor: Any?
	private var down: NSPoint?
	private var magnification: CGFloat = 0
	private var rotation: CGFloat = 0
	private(set) var editedID: UUID?
	private var localID: UUID? { source?.layer == layer ? source?.id : nil }
	private var entry: BindingEntry { BindingEntry(domain: catalog.domain, layer: layer, index: 0, fields: fields) }
	private var listening: Bool { monitor != nil }

	private let heading = NSTextField(labelWithString: "")
	private let actionLabel = NSTextField(labelWithString: inputString("ActionLabel"))
	private let picker = NSPopUpButton()
	private let amountLabel = NSTextField(labelWithString: inputString("Amount"))
	private let amount = NSTextField()
	private let unit = NSTextField(labelWithString: "")
	private let triggerLabel = NSTextField(labelWithString: "")
	private let prior = NSTextField(labelWithString: "")
	private let input = NSTextField(labelWithString: "")
	private let trigger = NSButton()
	private let reverse = NSButton(checkboxWithTitle: inputString("Reverse"), target: nil, action: nil)
	private let plainDrag = NSButton()
	private let note = NSTextField(wrappingLabelWithString: "")
	private let conflict = NSPopUpButton()
	private let remove = NSButton()
	private let cancel = NSButton()
	private let apply = NSButton()

	init(editor: InputBindingEditor, device: InputDevice, catalog: InputCatalog, mode: ViewerMode,
		 layer: BindingLayer, source: BindingEntry?, preset: BindingFields, cancelRemote: (() -> Void)?) {
		self.editor = editor
		self.device = device
		self.catalog = catalog
		self.mode = mode
		self.layer = layer
		self.source = source
		self.cancelRemote = cancelRemote
		fields = source?.fields ?? preset
		super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 260),
				   styleMask: [.titled], backing: .buffered, defer: false)
		isReleasedWhenClosed = false
		worksWhenModal = true
		contentView = InputSheetContent(frame: contentRect(forFrameRect: frame))
		configure()
		setNumber()
		refresh()
		initialFirstResponder = trigger
	}

	private func configure() {
		heading.font = .systemFont(ofSize: 14, weight: .semibold)
		picker.identifier = .init("action")
		picker.target = self
		picker.action = #selector(changeAction)
		catalog.populate(picker, layer: layer)
		if !picker.selectItem(withTag: (fields["action"] as? NSNumber)?.intValue ?? -1) {
			picker.selectItem(at: 0)
		}
		amount.identifier = .init("parameter")
		amount.delegate = self
		amount.alignment = .right
		amount.setAccessibilityLabel(amountLabel.stringValue)
		triggerLabel.stringValue = inputString(device == .keyboard ? "Key" : "Trigger")
		for label in [actionLabel, amountLabel, triggerLabel] {
			label.alignment = .right
			label.textColor = .secondaryLabelColor
		}
		reverse.identifier = .init("reverse")
		reverse.state = source?.switchAction == true ? .on : .off
		reverse.target = self
		reverse.action = #selector(selectionChanged)
		note.identifier = .init("note")
		note.font = .systemFont(ofSize: 12)
		input.identifier = .init("recorded")
		input.alignment = .center
		input.font = .systemFont(ofSize: 13, weight: .medium)
		input.isBordered = true
		input.isBezeled = false
		input.drawsBackground = true
		input.backgroundColor = .textBackgroundColor
		input.lineBreakMode = .byTruncatingMiddle
		prior.lineBreakMode = .byTruncatingMiddle
		prior.alignment = .right
		conflict.identifier = .init("conflict")
		conflict.target = self
		conflict.action = #selector(selectionChanged)
		conflict.autoenablesItems = false
		func button(_ b: NSButton, _ id: String, _ title: String, _ action: Selector) {
			b.bezelStyle = .rounded
			b.title = inputString(title)
			b.identifier = .init(id)
			b.target = self
			b.action = action
		}
		button(trigger, "trigger", "Record", #selector(toggleCapture))
		button(plainDrag, "plainDrag", "Motion1", #selector(usePlainDrag))
		button(cancel, "cancel", "Cancel", #selector(dismiss))
		button(remove, "remove", "Delete", #selector(deleteBinding))
		button(apply, "apply", "Apply", #selector(applyBinding))
		cancel.keyEquivalent = "\u{1b}"
		apply.keyEquivalent = "\r"
		remove.isHidden = localID == nil
		if let source, let id = localID, var profile = editor.profile {
			profile.remove(id)
			if let next = source.winner(in: profile, at: layer) {
				if layer != .base && next.layer == .base { remove.title = inputString("Restore") }
				remove.toolTip = remove.title + " → " + catalog.title(next)
			}
		}
		let controls: [NSView] = [heading, actionLabel, picker, amountLabel, amount, unit, triggerLabel,
								 prior, input, trigger, plainDrag, reverse, note, conflict, remove, cancel, apply]
		for view in controls { contentView?.addSubview(view) }
	}

	private func setNumber() {
		guard let p = entry.spec.parameter else { return }
		let n = fields["value"] == nil && source?.spec.code != entry.spec.code ? p.initial : p.effective(fields["value"])
		initialText = p.string(n)
		amount.stringValue = initialText
		unit.stringValue = p.localizedUnit
	}

	@objc private func changeAction() {
		stopCapture()
		let code = picker.selectedTag()
		fields["action"] = code >= 0 ? code : nil
		fields["value"] = source?.spec.code == Int32(code) ? source?.fields["value"] : nil
		setNumber()
		refresh()
	}

	@objc private func selectionChanged() { refresh() }
	func controlTextDidChange(_ obj: Notification) { refresh() }

	private func candidate() -> BindingFields? {
		let spec = entry.spec
		var result = fields
		if let p = spec.parameter {
			let text = amount.currentEditor()?.string ?? amount.stringValue
			if source?.spec.code != spec.code || text != initialText {
				guard let n = Double(text), p.range.contains(n), p.kind == .decimal || n.rounded() == n else { return nil }
				result["value"] = p.kind == .integer ? NSNumber(value: Int32(n)) : NSNumber(value: Float(n))
			}
		}
		let reversed = spec.supportsDirectionReverse ? reverse.state == .on
			: source?.spec.code == spec.code && source?.switchAction == true
		if reversed != (source?.switchAction ?? false) { result["switchAction"] = reversed }
		return result
	}

	private func changes(_ result: BindingFields) -> BindingFields {
		var patch = result.filter { key, value in
			(source?.fields[key] as? NSObject)?.isEqual(value) != true
		}
		if entry.spec.code != source?.spec.code && result["value"] == nil && source?.fields["value"] != nil {
			patch["value"] = NSNull()
		}
		return patch
	}

	private func updateConflicts(_ local: [BindingEntry], target: BindingEntry) {
		let matches = fields["modifier"] == nil ? [] : local.filter {
			$0.id != localID && target.lookup.matches($0.fields)
		}
		if conflicts.map(\.id) != matches.map(\.id) {
			conflicts = matches
			conflict.removeAllItems()
			if !matches.isEmpty {
				conflict.addItems(withTitles: [inputString("Conflict"), inputString("Keep")])
				for (i, other) in matches.enumerated() {
					conflict.addItem(withTitle: inputString("Replace") + " #\(i + 1) · " + catalog.title(other) + (other.switchAction ? " ⇄" : ""))
				}
			}
		}
		conflict.isHidden = matches.isEmpty || listening
	}

	private func refresh() {
		guard let profile = editor.profile else { return }
		let target = entry
		let hasAction = picker.selectedTag() >= 0 && fields["action"] is NSNumber
		let hasTrigger = fields["modifier"] != nil
		let valid = hasAction && target.spec.allowsNew(target.trigger, layer: layer)
		let current = hasTrigger ? InputCatalog.triggerName(target) : inputString("Unassigned")
		let reserved = !target.canAssign(replacing: source)
		let fallback = layer == .base || !hasTrigger || reserved ? nil : target.winner(in: profile, at: .base)
		let overriding = localID == nil && fallback != nil
		let command = localID != nil ? "Edit" : overriding ? "Override" : "New"
		let scope: String
		if layer == .base {
			scope = inputString("Common")
		} else if device == .remote {
			scope = inputString("Layer\(layer.rawValue)")
		} else {
			scope = InputCatalog.modeNames[Int(mode.rawValue)]
		}
		heading.stringValue = String(format: inputString(command + "Title"), scope)
		self.title = heading.stringValue
		apply.title = inputString(command)
		reverse.isHidden = !hasAction || !target.spec.supportsDirectionReverse
		amount.isHidden = !hasAction || target.spec.parameter == nil
		amountLabel.isHidden = amount.isHidden
		unit.isHidden = amount.isHidden
		let original = source.map(InputCatalog.triggerName)
		prior.isHidden = original == nil || (!listening && original == current)
		prior.stringValue = (original ?? "") + "  →"
		prior.toolTip = original
		let prompt = device == .keyboard ? "Listening" : device == .mouse ? "ListenMouse" : "ListenRemote"
		input.stringValue = listening ? inputString(prompt) : current
		input.toolTip = input.stringValue
		input.textColor = listening ? .controlAccentColor : .labelColor
		trigger.title = inputString(listening ? "Stop" : device == .keyboard ? "Record" : "Begin")
		plainDrag.isHidden = true
		if device == .mouse, case .drag(_, .some, _) = target.trigger { plainDrag.isHidden = listening }
		for control in [picker, amount, remove, reverse] as [NSControl] { control.isEnabled = !listening }
		updateConflicts(reserved ? [] : profile.entries(catalog.domain, layer), target: target)

		let result = candidate()
		let error: String?
		if listening { error = nil }
		else if reserved { error = String(format: inputString("Reserved"), current) }
		else if hasAction && result == nil { error = inputString(target.spec.code == 39 && device != .mouse ? "PercentRange" : "Number") }
		else if hasTrigger && hasAction && !valid { error = inputString("Invalid") }
		else { error = nil }
		var notes: [String] = []
		if let error { notes.append(error) }
		else if !conflicts.isEmpty && !listening {
			notes.append(String(format: inputString("ConflictMessage"), current, conflicts.map(catalog.title).joined(separator: ", ")))
		} else if let fallback, !listening {
			let keepsCommon = layer == .mode3 && (30...33).contains(target.spec.code) &&
				ShortcutKey(target.trigger)?.keepsCommonActionInOriginalPanel(fallback.spec.code, reverses: fallback.switchAction) == true
			notes.append(String(format: inputString(keepsCommon ? "OriginalFallback" : "Fallback"), current, catalog.title(fallback)))
		} else if let source, layer != source.layer && !listening {
			notes.append(String(format: inputString("StillAvailable"), InputCatalog.triggerName(source)))
		}
		if !reserved && layer == .base { notes.append(inputString("CommonScope")) }
		if !reserved && layer == .mode3 && device != .mouse { notes.append(inputString("KeyScope")) }
		if !reserved, let preview = target.spec.preview(readFromLeft: false), hasAction {
			notes.append("◧ " + NSLocalizedString(preview, comment: ""))
		}
		note.textColor = error == nil ? .secondaryLabelColor : .systemRed
		note.stringValue = notes.joined(separator: "\n")
		note.isHidden = notes.isEmpty
		let different = result.map { !changes($0).isEmpty } ?? false
		apply.isEnabled = !listening && valid && error == nil && (conflicts.isEmpty || conflict.indexOfSelectedItem > 0)
			&& (different || conflict.indexOfSelectedItem >= 2)
		layoutSheet()
	}

	private func layoutSheet() {
		let width: CGFloat = 444, inset: CGFloat = 20, x: CGFloat = 87
		let right = width - inset, fieldWidth = right - x
		var y = inset
		func frame(_ view: NSView, _ left: CGFloat, _ w: CGFloat, _ height: CGFloat, _ dy: CGFloat = 0) {
			view.frame = NSRect(x: left, y: y + dy, width: w, height: height)
		}
		func label(_ view: NSTextField) { frame(view, inset, x - inset - 10, 18, 4) }
		func buttonWidth(_ b: NSButton) -> CGFloat { max(76, b.intrinsicContentSize.width + 8) }
		frame(heading, inset, right - inset, 22)
		y += 35
		label(actionLabel)
		frame(picker, x - 3, fieldWidth + 6, 27)
		y += 36
		if !amount.isHidden {
			label(amountLabel)
			frame(amount, x, 102, 24)
			frame(unit, x + 109, fieldWidth - 109, 18, 3)
			y += 35
		}
		label(triggerLabel)
		let button = buttonWidth(trigger)
		let before = prior.isHidden ? 0 : min(104, prior.intrinsicContentSize.width + 10)
		frame(prior, x, before, 20, 4)
		frame(input, x + before, fieldWidth - before - button - 8, 23, 2)
		frame(trigger, right - button, button, 27)
		y += 34
		if !plainDrag.isHidden {
			frame(plainDrag, x, buttonWidth(plainDrag), 26)
			y += 31
		}
		if !reverse.isHidden {
			frame(reverse, x, fieldWidth, 21)
			y += 27
		}
		if !note.isHidden {
			let rect = NSRect(x: 0, y: 0, width: right - inset, height: 1000)
			let h = ceil(note.cell?.cellSize(forBounds: rect).height ?? 20)
			frame(note, inset, rect.width, h, 4)
			y += h + 9
		}
		if !conflict.isHidden {
			frame(conflict, inset - 3, right - inset + 6, 27)
			y += 31
		}
		y += 10
		let okX = right - buttonWidth(apply)
		let cancelX = okX - 8 - buttonWidth(cancel)
		frame(remove, inset, min(buttonWidth(remove), cancelX - inset - 8), 27)
		frame(cancel, cancelX, buttonWidth(cancel), 27)
		frame(apply, okX, buttonWidth(apply), 27)
		let size = NSSize(width: width, height: y + 27 + inset)
		if contentView?.frame.size != size { setContentSize(size) }
	}

	@objc private func applyBinding() {
		refresh()
		guard apply.isEnabled, let result = candidate() else { return }
		let patch = changes(result)
		if conflict.indexOfSelectedItem >= 2 {
			let target = conflicts[conflict.indexOfSelectedItem - 2]
			var replacement: BindingFields = [:]
			let keys = device == .mouse ? ["button"] : ["key", "keyname"]
			for key in keys + ["action", "value", "switchAction", "modifier"] {
				replacement[key] = result[key] ?? NSNull()
			}
			guard editor.edit(target.id, changes: replacement) else { return }
			if let id = localID { _ = editor.remove(id) }
			editedID = target.id
		} else if let id = localID {
			guard editor.edit(id, changes: patch) else { return }
			editedID = id
		} else if let source {
			editedID = editor.overrideBase(source.id, layer: layer.rawValue, changes: patch)
		} else {
			editedID = editor.append(result, device: device, layer: layer.rawValue)
		}
		if editedID != nil { end(.OK) }
	}

	@objc private func deleteBinding() {
		guard !listening, let id = localID, editor.remove(id) else { return }
		if let profile = editor.profile { editedID = source?.winner(in: profile, at: layer)?.id }
		end(.OK)
	}

	private func end(_ response: NSApplication.ModalResponse) {
		stopCapture()
		sheetParent?.endSheet(self, returnCode: response)
	}

	@objc func dismiss() { end(.cancel) }

	override func cancelOperation(_ sender: Any?) {
		if listening { stopCapture(); refresh() }
		else { dismiss() }
	}

	override func resignKey() {
		super.resignKey()
		if listening { stopCapture(); refresh() }
	}

	private var acceptingInput: Bool { listening && isVisible && sheetParent?.attachedSheet === self }
	var recordingRemote: Bool { device == .remote && acceptingInput }

	func recordRemote(_ text: String) {
		guard recordingRemote, let code = text.utf16.first,
			  let index = InputCatalog.remoteCodes.firstIndex(of: Int32(code)) else { return }
		record(InputCatalog.remoteFields(index))
	}

	@objc private func usePlainDrag() {
		if case .drag(let b, _, let m) = entry.trigger { record(["button": b, "modifier": 100 + m]) }
	}

	private func record(_ recorded: BindingFields) {
		stopCapture()
		fields.merge(recorded) { _, new in new }
		refresh()
		makeFirstResponder(!conflict.isHidden ? conflict : apply.isEnabled ? apply : trigger)
	}

	private func stopCapture() {
		guard let monitor else { return }
		NSEvent.removeMonitor(monitor)
		self.monitor = nil
		editor.endCapture()
		cancelRemote?()
		down = nil
	}

	@objc private func toggleCapture() {
		if listening {
			stopCapture()
		} else {
			guard sheetParent != nil, makeFirstResponder(trigger) else { return }
			cancelRemote?()
			editor.capture(device)
			magnification = 0
			rotation = 0
			monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
				.leftMouseUp, .rightMouseUp, .otherMouseUp, .swipe, .magnify, .rotate]) { [weak self] event in
				guard let self, self.isKeyWindow else { return event }
				return self.consume(event) ? nil : event
			}
		}
		refresh()
	}

	@objc func consume(_ event: NSEvent) -> Bool {
		guard acceptingInput, event.window === self else { return false }
		if event.type == .keyDown {
			if event.isARepeat { return true }
			if event.keyCode == 53 || event.charactersIgnoringModifiers == "\u{1b}" {
				cancelOperation(nil)
				return true
			}
			guard device == .keyboard else { return false }
			if let recorded = InputBindingEditor.keyboardFields(event) { record(recorded) }
			return true
		}
		guard device == .mouse else { return false }
		let point = event.locationInWindow
		var button: Int
		var modifier = ViewerActionResolver.mouseMask(event)
		switch event.type {
		case .leftMouseDown, .rightMouseDown, .otherMouseDown:
			guard input.bounds.contains(input.convert(point, from: nil)) else { return false }
			down = point
			return true
		case .leftMouseUp, .rightMouseUp, .otherMouseUp:
			guard let down else { return false }
			button = Int(ViewerActionResolver.mouseButton(event))
			let direction = ViewerMouseGesture.gestureCode(movedX: point.y - down.y, movedY: point.x - down.x)
			if direction >= 0 { modifier += picker.selectedTag() == 41 ? 100 : (direction + 2) * 100 }
			else { modifier = ViewerActionResolver.clickMask(event) }
		case .swipe:
			guard event.deltaX != 0 || event.deltaY != 0 else { return true }
			button = event.deltaX < 0 ? 1000 : event.deltaX > 0 ? 2000 : event.deltaY < 0 ? 3000 : 4000
		case .magnify:
			if event.phase == .began { magnification = 0 }
			magnification += event.magnification
			guard abs(magnification) > 0.2 else { return true }
			button = magnification < 0 ? 5000 : 6000
		case .rotate:
			if event.phase == .began { rotation = 0 }
			rotation += CGFloat(event.rotation)
			guard abs(rotation) > 15 else { return true }
			button = rotation < 0 ? 7000 : 8000
		default: return false
		}
		record(["button": button, "modifier": modifier])
		return true
	}
}
