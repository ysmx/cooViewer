//
//  ViewerActionResolver.swift
//  cooViewer
//
//  Resolves saved bindings to the action numbers shared by the viewer,
//  menu and thumbnail grid without depending on Controller state.
//

import AppKit

/// The outcome of a successful resolution: the (possibly mirrored) action
/// code to execute, plus the raw binding dictionary that matched - callers
/// still need the latter because some action bodies read extra per-binding
/// data out of it directly (e.g. skip/scroll/zoom amount under "value").
@objc final class ViewerActionResolution: NSObject {
	@objc let action: Int32
	@objc fileprivate(set) var executable = true
	@objc let binding: [String: Any]

	@objc init(action: Int32, binding: [String: Any]) {
		self.action = action
		self.binding = binding
	}
}

@objc final class ViewerActionResolver: NSObject {

	/// Key-side left/right mirror table: when a matched binding has
	/// `switchAction` set and the book reads left-to-right, its action swaps
	/// to the paired action so "next/previous"-style actions stay physically
	/// consistent regardless of reading direction. Verbatim copy of the
	/// switch previously inlined in `-getKeyAction:mod:mode:slideshow:`
	/// (covers actions up to 36).
	private static let keyMirrorPairs: [Int32: Int32] = [
		0: 1, 1: 0,
		2: 3, 3: 2,
		4: 5, 5: 4,
		6: 7, 7: 6,
		8: 9, 9: 8,
		13: 14, 14: 13,
		26: 27, 27: 26,
		35: 36, 36: 35,
	]

	/// Mouse-side mirror table. Verbatim copy of the switch previously
	/// inlined in `-getMouseAction:mod:mode:left:` (covers actions up to 45).
	/// Note this does not cover the same action range as `keyMirrorPairs` -
	/// the two tables were written independently and have historically
	/// drifted (see issue #9); preserved as-is rather than reconciled, since
	/// that would be a behavior change beyond this extraction's scope.
	private static let mouseMirrorPairs: [Int32: Int32] = [
		6: 7, 7: 6,
		8: 9, 9: 8,
		10: 11, 11: 10,
		12: 13, 13: 12,
		14: 15, 15: 14,
		19: 20, 20: 19,
		33: 34, 34: 33,
		44: 45, 45: 44,
	]

	/// `bindings` is the raw array of key-binding dictionaries (each with
	/// "key"/"modifier"/"action"/"switchAction" entries, as built in
	/// +[PreferenceController defaultKeyArray] and edited via the
	/// Preferences input table). Returns the first matching binding
	/// (with its action code already mirrored, if applicable), or nil.
	@objc static func resolveKeyAction(character: unichar, modifier: Int32, bindings: [[String: Any]], readFromLeft: Bool,
									   surface: InputTriggerKind = .keyboard) -> ViewerActionResolution? {
		let lookup = BindingLookup(domain: .key, code: Int32(character), modifier: modifier)
		return bridge(lookup.resolve(bindings, readFromLeft: readFromLeft, surface: surface))
	}

	static func mirror(_ action: Int32, domain: BindingDomain) -> Int32? {
		(domain == .key ? keyMirrorPairs : mouseMirrorPairs)[action]
	}

	// The original-size window shares directional scrolling with Actual Size,
	// but keeps common page shortcuts and its own Space and arrow handling.
	@objc(originalImageBindings:actualSize:)
	static func originalImageBindings(_ base: [BindingFields], actualSize: [BindingFields]) -> [BindingFields] {
		var seen = Set<ShortcutKey>()
		let scroll = actualSize.filter { binding in
			guard let key = ShortcutKey(binding: binding), seen.insert(key).inserted,
				  (30...33).contains(ActionSpec(domain: .key, fields: binding).code) else { return false }
			let lookup = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
			guard case .matchedExecutable(let common, let action) = lookup.resolve(base, readFromLeft: false, surface: .fullImagePanel) else { return true }
			return !key.keepsCommonActionInOriginalPanel(action, reverses: (common["switchAction"] as? NSNumber)?.boolValue == true)
		}
		return scroll + base
	}

	// Preserve non-nil matches and the original action number for legacy callers.
	private static func bridge(_ result: BindingResult<BindingFields>) -> ViewerActionResolution? {
		switch result {
		case .noMatch: return nil
		case .matchedExecutable(let fields, let action):
			return ViewerActionResolution(action: action, binding: fields)
		case .matchedNoOp(let fields):
			let resolution = ViewerActionResolution(action: (fields["action"] as? NSNumber)?.int32Value ?? 0, binding: fields)
			resolution.executable = false
			return resolution
		}
	}

	/// Mode bindings precede the base bindings. Only the first use of a key can win.
	@objc static func menuBinding(action: Int32, bindings: [[String: Any]], readFromLeft: Bool,
								  canUndo: Bool = false, canRedo: Bool = false, grid: Bool = false) -> [String: Any]? {
		let context = Keymap.Context(readFromLeft: readFromLeft, surface: grid ? .thumbnail : .keyboard, undo: canUndo, redo: canRedo)
		var selected: BindingFields?
		Keymap.visit(bindings, context: context) { entry in
			guard entry.action == action, (entry.fields["key"] as? String)?.utf16.count == 1 else { return false }
			switch (action, entry.key.code, entry.key.modifiers) {
			case (0...1, 32, _),
				 (2...3, 0xF702...0xF703, 1),         // Shift — move one page
				 (4...5, 0xF702...0xF703, _), (21, 13, _),
				 (8, 0xF701, 0), (9, 0xF700, 0),       // Next / previous book
				 (35, 0xF701, 1), (36, 0xF700, 1),     // Shift — subfolders
				 (55, 0xF700, 2), (56, 0xF701, 2),     // Option — first / last
				 (57, 0xF701, 16), (58, 0xF700, 16):   // Command — open / parent
				selected = entry.fields
				return true
			default:
				if selected == nil { selected = entry.fields }
				return false
			}
		}
		return selected
	}

	/// Same as `resolveKeyAction`, for mouse-binding dictionaries (each with
	/// "button"/"modifier"/"action"/"switchAction" entries, as built in
	/// +[PreferenceController setDefaultMouseArray]).
	@objc static func resolveMouseAction(button: Int32, modifier: Int32, bindings: [[String: Any]], readFromLeft: Bool) -> ViewerActionResolution? {
		let lookup = BindingLookup(domain: .mouse, code: button, modifier: modifier)
		return bridge(lookup.resolve(bindings, readFromLeft: readFromLeft))
	}

	// Mouse preferences have their own stable numbering. Resolve the side
	// after mirroring. Pointer-specific clicks and drag tracking have no
	// equivalent key command, so they never fall through to a reader action.
	@objc(viewerActionForMouse:forward:)
	static func viewerAction(mouse: Int32, forward: Bool) -> Int32 {
		switch mouse {
		case 0...4: return 2 * mouse + (forward ? 0 : 1)
		case 5: return forward ? 13 : 14
		case 6...26, 28...29: return mouse - 6
		case 31...40: return mouse - 7
		case 42: return forward ? 27 : 26
		case 43...45, 49...53: return mouse - 9
		case 46: return forward ? 35 : 36
		case 47...48: return mouse - 10
		case 55: return forward ? 41 : 40
		case 56...58: return mouse - 11
		case 60...70: return mouse - 12
		default: return -1
		}
	}

	@objc(mouseMask:)
	static func mouseMask(_ event: NSEvent) -> Int32 {
		InputTrigger.keyboardMask(event.modifierFlags, code: 0) & 7
	}

	@objc(clickMask:)
	static func clickMask(_ event: NSEvent) -> Int32 {
		let mask = mouseMask(event)
		return mouseButton(event) == 1 && event.modifierFlags.contains(.command) ? mask | 16 : mask
	}

	// AppKit gives primary and secondary clicks their own event types.
	// Only other buttons need their device-specific number.
	@objc(mouseButton:)
	static func mouseButton(_ event: NSEvent) -> Int32 {
		switch event.type {
		case .leftMouseDown, .leftMouseDragged, .leftMouseUp: return 0
		case .rightMouseDown, .rightMouseDragged, .rightMouseUp: return 1
		default: return Int32(event.buttonNumber)
		}
	}

	@objc(isContextMenuClick:)
	static func isContextMenuClick(_ event: NSEvent) -> Bool {
		BindingLookup(domain: .mouse, code: mouseButton(event), modifier: clickMask(event)).fixedClick != nil
	}

	@objc(layerForKind:mode:)
	static func bindingLayer(_ kind: InputTriggerKind, mode: Int32) -> Int32 {
		BindingLayer.resolve(for: kind, viewerMode: ViewerMode(rawValue: mode) ?? .fitScreen).rawValue
	}

	@objc(searchKind:mode:modifier:visit:)
	static func search(_ kind: InputTriggerKind, mode: Int32, modifier: Int32, visit: (Int32, Int32) -> Bool) {
		BindingLookup.search(kind: kind, mode: ViewerMode(rawValue: mode) ?? .fitScreen, modifier: modifier) {
			visit($0.rawValue, $1)
		}
	}

	@objc(keyboardCode:surface:)
	static func keyboardCode(_ code: UInt16, surface: InputTriggerKind) -> UInt16 {
		InputTrigger.eventCode(code, device: .keyboard, surface: surface)
	}

	@objc(selectsGridNumber:modifier:hasBinding:)
	static func selectsGridNumber(_ code: UInt16, modifier: Int32, hasBinding: Bool) -> Bool {
		ShortcutKey(code, modifier).selectsGridNumber(hasBinding: hasBinding)
	}

	@objc(keyboardMask:code:)
	static func keyboardMask(_ flags: UInt, code: UInt16) -> Int32 {
		InputTrigger.keyboardMask(NSEvent.ModifierFlags(rawValue: flags), code: code)
	}

	@objc(isPanelSpace:)
	static func isPanelSpace(_ code: UInt16) -> Bool { code == 32 }

	@objc(scrollBindings:)
	static func scrollBindings(_ bindings: [BindingFields]) -> [BindingFields] {
		bindings.filter { ($0["action"] as? NSNumber)?.int32Value == 41 }
	}

	@objc(armsScroll:button:modifier:mode:)
	static func armsScroll(_ candidates: [BindingFields], button: Int32, modifier: Int32, mode: Int32) -> Bool {
		guard bindingLayer(.dragScroll, mode: mode) != 0 else { return false }
		let lookup = BindingLookup(domain: .mouse, code: button, modifier: modifier)
		return candidates.contains(where: lookup.matchesScroll)
	}
}
