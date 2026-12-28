import AppKit

typealias BindingFields = [String: Any]

enum BindingLayer: Int32, CaseIterable { case base, mode2, mode3 }
enum ViewerMode: Int32, CaseIterable { case fitScreen, fitWidth, actualSize, dividedWidth }
@objc enum InputTriggerKind: Int {
	case keyboard, remote, click, drag, directionalDrag, dragScroll, multiTouch, thumbnail, fullImagePanel
}
@objc enum InputDevice: Int { case keyboard, remote, mouse }

extension BindingLayer {
	static func resolve(for kind: InputTriggerKind, viewerMode: ViewerMode) -> BindingLayer {
		if kind == .thumbnail || kind == .fullImagePanel { return .base }
		switch viewerMode {
		case .fitScreen: return .base
		case .fitWidth: return .mode2
		case .actualSize: return .mode3
		case .dividedWidth: return kind == .click ? .mode2 : .mode3
		}
	}
}

enum BindingDomain: String, CaseIterable {
	case key = "KeyArray", mouse = "MouseArray"

	func defaultsKey(_ layer: BindingLayer) -> String {
		rawValue + (layer == .base ? "" : "Mode\(layer.rawValue + 1)")
	}

	func device(_ fields: BindingFields) -> InputDevice {
		if self == .mouse { return .mouse }
		return (fields["modifier"] as? NSNumber)?.int32Value == 100 ? .remote : .keyboard
	}
}

enum InputTrigger: Equatable {
	case keyboard(UInt16, Int32)
	case remote(UInt16)
	case click(Int32, Int32)
	case drag(Int32, direction: Int32?, modifiers: Int32)
	case multiTouch(Int32, Int32)
	case raw(InputDevice, NSDictionary)

	// Stored keys are never normalized, even when they contain U+0008.
	static func decode(_ fields: BindingFields, domain: BindingDomain) -> Self {
		let device = domain.device(fields)
		let trigger: Self?
		switch device {
		case .keyboard, .remote: trigger = decodeKey(fields, device: device)
		case .mouse: trigger = decodeMouse(fields)
		}
		return trigger ?? .raw(device, fields as NSDictionary)
	}

	private static func decodeKey(_ fields: BindingFields, device: InputDevice) -> Self? {
		guard let text = fields["key"] as? String, let code = text.utf16.first,
			  let mod = (fields["modifier"] as? NSNumber)?.int32Value else { return nil }
		if device == .remote {
			guard text.utf16.count == 1, (2...4096).contains(code), code.nonzeroBitCount == 1 else { return nil }
			return .remote(code)
		}
		return (0...31).contains(mod) ? .keyboard(code, mod) : nil
	}

	private static func decodeMouse(_ fields: BindingFields) -> Self? {
		guard let button = (fields["button"] as? NSNumber)?.int32Value,
			  let mod = (fields["modifier"] as? NSNumber)?.int32Value else { return nil }
		if (1000...8000).contains(button), button % 1000 == 0, (0...7).contains(mod) {
			return .multiTouch(button, mod)
		}
		if button == 1, (16...23).contains(mod) { return .click(button, mod) }
		guard (0...31).contains(button), (0...507).contains(mod), mod % 100 <= 7 else { return nil }
		if mod < 100 { return .click(button, mod) }
		return .drag(button, direction: mod < 200 ? nil : mod / 100, modifiers: mod % 100)
	}

	static func eventCode(_ code: UInt16, device: InputDevice, surface: InputTriggerKind) -> UInt16 {
		device == .keyboard && surface != .fullImagePanel && code == 8 ? 127 : code
	}

	static func keyboardMask(_ flags: NSEvent.ModifierFlags, code: UInt16) -> Int32 {
		var mask: Int32 = 0
		if flags.contains(.shift) { mask |= 1 }
		if flags.contains(.option) { mask |= 2 }
		if flags.contains(.control) { mask |= 4 }
		if flags.contains(.numericPad), !(0xF700...0xF703).contains(code) { mask |= 8 }
		if flags.contains(.command) { mask |= 16 }
		return mask
	}
}

struct ShortcutKey: Hashable {
	let code: UInt16
	let modifiers: Int32

	init(_ code: UInt16, _ modifiers: Int32 = 0) {
		self.code = code
		self.modifiers = modifiers
	}

	// Use the same wire values as BindingLookup.matches, including old rows
	// that omitted the modifier. Remote buttons share the storage only.
	init?(binding: BindingFields) {
		guard let code = (binding["key"] as? String)?.utf16.first else { return nil }
		let mask = (binding["modifier"] as? NSNumber)?.int32Value ?? 0
		guard mask != 100 else { return nil }
		self.init(code, mask)
	}

	init?(event: NSEvent, surface: InputTriggerKind = .keyboard) {
		guard let first = event.charactersIgnoringModifiers?.utf16.first else { return nil }
		let code = InputTrigger.eventCode(first, device: .keyboard, surface: surface)
		self.init(code, InputTrigger.keyboardMask(event.modifierFlags, code: code))
	}

	init?(_ trigger: InputTrigger) {
		guard case .keyboard(let code, let flags) = trigger else { return nil }
		self.init(code, flags)
	}

	private static func command(_ character: Unicode.Scalar, _ extra: Int32 = 0) -> ShortcutKey {
		ShortcutKey(UInt16(character.value), 16 | extra)
	}
	static let modeKeys = "1234".unicodeScalars.map { command($0) }
	static let close = command("w")
	static let filterByName = command("f")
	static let clearFilter = command("f", 1)
	static let imageAdjustments = command("7")
	static let undo = command("z")
	static let redo = command("z", 1)
	static let menuKeys: [Int32: ShortcutKey] = [
		41: command("5"), 40: command("6"), 48: command("o", 1), 46: close, 50: command("m")
	]
	private static let applicationKeys = Set(modeKeys).union(menuKeys.values).union([
		command("o"), command("q"), command(","), command("h"), command("h", 2), command("w", 2), clearFilter
	])

	// AppKit may report a shifted equivalent in either case. Compare the
	// character and modifier mask, never the localized key-cap label.
	func menuEquivalent(undo: Bool, redo: Bool) -> ShortcutKey? {
		guard modifiers & 16 != 0 else { return nil }
		let key = ShortcutKey((65...90).contains(code) ? code + 32 : code, modifiers)
		if key == Self.undo { return undo ? key : nil }
		if key == Self.redo { return redo ? key : nil }
		return Self.applicationKeys.contains(key) ? key : nil
	}

	func claimedByMenu(undo: Bool, redo: Bool) -> Bool {
		menuEquivalent(undo: undo, redo: redo) != nil
	}

	// Plain digits always select a grid. The keypad does so only if the
	// winning binding is absent, including bindings that cannot run here.
	func selectsGridNumber(hasBinding: Bool) -> Bool {
		(48...57).contains(code) && (modifiers == 0 || modifiers == 8 && !hasBinding)
	}

	var handledByOriginalPanel: Bool {
		[32, 0xF700, 0xF701, 0xF702, 0xF703, 0xF729, 0xF72B, 0xF72C, 0xF72D].contains(code)
	}

	// A reader-only scroll binding must not take a page turn or Close away
	// from the separate window. Only the factory A/D pair serves both roles.
	func keepsCommonActionInOriginalPanel(_ action: Int32, reverses: Bool) -> Bool {
		guard !handledByOriginalPanel, [0, 1, 46].contains(action) else { return false }
		if modifiers == 0 && reverses {
			switch (Unicode.Scalar(code), action) {
			case ("a", 0), ("d", 1): return false
			default: break
			}
		}
		return true
	}
}

enum BindingResult<Entry> {
	case noMatch
	case matchedExecutable(Entry, Int32)
	case matchedNoOp(Entry)

	var entry: Entry? {
		switch self {
		case .noMatch: return nil
		case .matchedExecutable(let entry, _), .matchedNoOp(let entry): return entry
		}
	}
}

struct BindingLookup: Hashable {
	let domain: BindingDomain
	let code: Int32
	let modifier: Int32

	// Only the trigger and its stable identity are shared. Each lookup gets its own editable fields.
	private struct ContextMenuClick: Sendable {
		let button: Int32
		let modifier: Int32
		let id = UUID()

		var entry: BindingEntry {
			BindingEntry(domain: .mouse, layer: .base, index: -1,
						 fields: ["button": button, "modifier": modifier, "action": 59], id: id)
		}
	}

	private static let fixedClicks = [ContextMenuClick(button: 1, modifier: 0), ContextMenuClick(button: 0, modifier: 4)]
	static var contextMenuClicks: [BindingEntry] { fixedClicks.map(\.entry) }

	var fixedClick: BindingEntry? {
		guard domain == .mouse else { return nil }
		return Self.fixedClicks.first { $0.button == code && $0.modifier == modifier }?.entry
	}

	// Matching uses the legacy wire values independently of editor support.
	func matches(_ fields: BindingFields) -> Bool {
		guard (fields["modifier"] as? NSNumber)?.int32Value ?? 0 == modifier else { return false }
		switch domain {
		case .key: return Int32((fields["key"] as? String)?.utf16.first ?? 0) == code
		case .mouse: return (fields["button"] as? NSNumber)?.int32Value ?? 0 == code
		}
	}

	func matchesScroll(_ fields: BindingFields) -> Bool {
		domain == .mouse && (100...107).contains(modifier) &&
			(fields["action"] as? NSNumber)?.int32Value == 41 && matches(fields)
	}

	// A single lookup and a full-keymap walk both resolve the winning row
	// here. A non-executable first match must still shadow later bindings.
	func result<Entry>(_ entry: Entry, fields: BindingFields, context: Keymap.Context) -> BindingResult<Entry> {
		if domain == .key, modifier != 100 {
			guard let code = UInt16(exactly: code), context.permits(ShortcutKey(code, modifier)) else { return .noMatch }
		}
		let spec = ActionSpec(domain: domain, fields: fields)
		guard spec.executable else { return .matchedNoOp(entry) }
		return .matchedExecutable(entry, spec.resolved(fields, readFromLeft: context.readFromLeft))
	}

	func resolve<Entry>(_ entries: [Entry], context: Keymap.Context, fixed: (BindingEntry) -> Entry,
						fields: (Entry) -> BindingFields) -> BindingResult<Entry> {
		if let click = fixedClick { return .matchedExecutable(fixed(click), click.spec.code) }
		guard let entry = entries.first(where: { matches(fields($0)) }) else { return .noMatch }
		return result(entry, fields: fields(entry), context: context)
	}

	func resolve(_ entries: [BindingFields], readFromLeft: Bool, surface: InputTriggerKind = .keyboard) -> BindingResult<BindingFields> {
		resolve(entries, context: .init(readFromLeft: readFromLeft, surface: surface), fixed: \.fields, fields: \.self)
	}

	static func search(kind: InputTriggerKind, mode: ViewerMode, modifier: Int32,
					   visit: (BindingLayer, Int32) -> Bool) {
		let target = BindingLayer.resolve(for: kind, viewerMode: mode)
		if kind == .dragScroll {
			if target != .base { _ = visit(target, modifier) }
			return
		}
		func searchLayers(_ mod: Int32) -> Bool {
			visit(target, mod) || (target != .base && visit(.base, mod))
		}
		if searchLayers(modifier) { return }
		if kind == .directionalDrag { _ = searchLayers(100) }
		// Older mouse profiles ignored Command. Preserve that behavior unless explicitly bound.
		if kind == .click && (16...23).contains(modifier) { _ = searchLayers(modifier & 7) }
	}
}

extension InputBindingEditor {
	@objc static func keyboardFields(_ event: NSEvent) -> BindingFields? {
		guard let text = event.charactersIgnoringModifiers, let first = text.utf16.first, first != 27 else { return nil }
		let code = InputTrigger.eventCode(first, device: .keyboard, surface: .keyboard)
		let mask = InputTrigger.keyboardMask(event.modifierFlags, code: code)
		let names: [UInt16: String] = [
			3: "enter", 9: "tab", 13: "return", 25: "tab", 32: "space", 127: "delete",
			0xF700: "up arrow", 0xF701: "down arrow", 0xF702: "left arrow", 0xF703: "right arrow",
			0xF728: "Fwd Delete", 0xF729: "home", 0xF72B: "end", 0xF72C: "page up",
			0xF72D: "page down", 0xF739: "clear", 0xF746: "help"
		]
		let prefix = [(1, "shift+"), (2, "option+"), (4, "control+"), (16, "command+"), (8, "num ")]
			.filter { mask & Int32($0.0) != 0 }.map { $0.1 }.joined()
		let name = (0xF704...0xF726).contains(code) ? "F\(code - 0xF703)" : names[code] ?? text
		return ["key": first == 8 ? "\u{7f}" : text, "modifier": mask, "keyname": prefix + name]
	}
}

extension BindingEntry {
	var lookup: BindingLookup {
		let key = Int32((fields["key"] as? String)?.utf16.first ?? 0)
		return BindingLookup(domain: domain, code: domain == .key ? key : (fields["button"] as? NSNumber)?.int32Value ?? 0,
							 modifier: (fields["modifier"] as? NSNumber)?.int32Value ?? 0)
	}

	var kind: InputTriggerKind {
		switch trigger {
		case .keyboard: return .keyboard
		case .remote: return .remote
		case .multiTouch: return .multiTouch
		case .drag(_, nil, _): return spec.code == 41 ? .dragScroll : .drag
		case .drag: return .directionalDrag
		default: return .click
		}
	}

	func winner(in profile: InputProfile, at layer: BindingLayer) -> BindingEntry? {
		let mode: ViewerMode = layer == .base ? .fitScreen : layer == .mode2 ? .fitWidth : .actualSize
		guard let match = profile.resolve(lookup, kind: kind, mode: mode).entry else { return nil }
		// A click inherited by ignoring Command isn't an assignment for this shortcut in the editor.
		if kind == .click && !lookup.matches(match.fields) { return nil }
		return match
	}
}


enum InputKeyColumn: Int, CaseIterable {
	case characters, arrows, other

	init(_ trigger: InputTrigger) {
		guard case .keyboard(let key, _) = trigger else { self = .other; return }
		switch key {
		case 0xF700...0xF703: self = .arrows
		case 0...32, 127, 0xF700...0xF8FF: self = .other
		default: self = .characters
		}
	}
}
