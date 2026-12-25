import Foundation

/// The old editor sorted its arrays even when no shortcut was edited. Compare
/// bindings, including inactive ones, before applying any older startup fixes.
@objc final class ShortcutMigration: NSObject {
	static let completed = "DidCheckNavigationShortcuts"
	static let backup = "KeyboardBeforeNavigationShortcuts"
	static let pending = "ShowNavigationShortcutChanges"
	static let tables = BindingLayer.allCases.map(BindingDomain.key.defaultsKey)

	private struct Key: Hashable {
		let text: String
		let modifiers: Int
		let action: Int
		let value: Int?
		let reversible: Bool

		init(_ text: String, _ modifiers: Int, _ action: Int, _ value: Int? = nil, reverse: Bool = false) {
			self.text = text
			self.modifiers = modifiers
			self.action = action
			self.value = value
			self.reversible = reverse
		}

		init?(_ fields: BindingFields) {
			guard let text = fields["key"] as? String, text.utf16.count == 1,
				  let modifiers = fields["modifier"] as? Int, let action = fields["action"] as? Int,
				  fields["value"] == nil || fields["value"] is Int,
				  fields["switchAction"] == nil || fields["switchAction"] is Bool,
				  fields.keys.allSatisfy({ ["key", "keyname", "modifier", "action", "value", "switchAction"].contains($0) })
			else { return nil }
			self.init(text, modifiers, action, fields["value"] as? Int, reverse: fields["switchAction"] as? Bool ?? false)
		}
	}

	// Keep the historical defaults independent of future changes to the factory layout.
	private enum Layout: Int, Comparable, CaseIterable {
		case original, fullscreen, switchback, hierarchy, commandOnly

		static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

		init?(_ defaults: UserDefaults) {
			guard let version = defaults.string(forKey: "Version") else { return nil }
			if version.hasPrefix("1.8.0b"), let build = Int(version.dropFirst(6)), (1...16).contains(build) {
				self = defaults.bool(forKey: "DidRemoveDefaultParentDeleteBinding") ? .commandOnly : .hierarchy
				return
			}
			let parts = version.split(separator: ".", omittingEmptySubsequences: false)
			guard parts.count == 3, parts[0] == "1", let patch = Int(parts[2]) else { return nil }
			switch (parts[1], patch) {
			case ("3", 9), ("4", 0...4), ("5", 0...3): self = .original
			case ("6", 0...1), ("7", 0...5): self = .fullscreen
			case ("7", 6...8): self = .switchback
			case ("7", 9): self = .hierarchy
			default: return nil
			}
		}

		func bindings(_ layer: BindingLayer) -> Set<Key> {
			let up = "\u{f700}", down = "\u{f701}", left = "\u{f702}", right = "\u{f703}"
			if layer != .base {
				var keys = [Key("\u{f72c}", 0, 24), Key("\u{f72d}", 0, 25), Key(" ", 1, 26), Key(" ", 0, 27),
							Key("\u{f729}", 0, 28), Key("\u{f72b}", 0, 29), Key(up, 0, 30, 20), Key(down, 0, 31, 20)]
				if layer == .mode3 { keys += [Key(left, 0, 32, 20), Key(right, 0, 33, 20)] }
				return Set(keys)
			}
			var keys = [Key(" ", 0, 0), Key(" ", 1, 1), Key("c", 0, 6), Key("d", 0, 7), Key("a", 0, 10),
						Key("s", 0, 11), Key("p", 0, 12), Key("\t", 0, 13, 10), Key("\u{19}", 1, 14, 10),
						Key("w", 0, 15), Key("q", 0, 16), Key("g", 0, 17), Key("t", 0, 18), Key("r", 0, 19),
						Key("o", 0, 20), Key("l", 0, 34), Key("\u{3}", 8, 21), Key("\r", 0, 21)]
			for (i, text) in ["z", "x", "Z", "X", "z", "x"].enumerated() {
				keys += [Key(text, i / 2, i, reverse: true), Key(i % 2 == 0 ? left : right, i / 2, i, reverse: true)]
			}
			for n in 0...9 { keys.append(Key(String(n), 0, 39, 10 * n)) }
			if self >= .fullscreen { keys.append(Key("f", 0, 49)) }
			if self >= .switchback { keys += [Key("b", 2, 53), Key("b", 0, 54)] }
			if self >= .hierarchy {
				keys += [Key(down, 0, 8), Key(up, 0, 9), Key(down, 1, 35), Key(up, 1, 36),
						 Key(up, 2, 55), Key(down, 2, 56), Key(down, 16, 57), Key(up, 16, 58)]
				if self == .hierarchy { keys.append(Key("\u{7f}", 0, 58)) }
			} else {
				keys += [Key(down, 0, 6), Key(up, 0, 7), Key("c", 4, 8), Key(down, 4, 8),
						 Key("d", 4, 9), Key(up, 4, 9), Key("C", 5, 35), Key(down, 5, 35),
						 Key("D", 5, 36), Key(up, 5, 36)]
			}
			return Set(keys)
		}
	}

	@objc static func migrate(_ defaults: UserDefaults, factory: BindingArrays) {
		guard !defaults.bool(forKey: completed) else { return }
		defer { defaults.set(true, forKey: completed) }
		guard let layout = Layout(defaults), defaults.object(forKey: backup) == nil else { return }
		var saved = BindingArrays(), keyboard = BindingArrays()
		for layer in BindingLayer.allCases {
			let table = BindingDomain.key.defaultsKey(layer)
			guard let rows = defaults.array(forKey: table) as? [BindingFields],
				  factory[table]?.contains(where: { BindingDomain.key.device($0) == .keyboard }) == true else { return }
			let keys = rows.filter { BindingDomain.key.device($0) == .keyboard }
			let parsed = keys.compactMap(Key.init)
			guard parsed.count == keys.count, Set(parsed) == layout.bindings(layer) else { return }
			saved[table] = rows
			keyboard[table] = keys
		}
		var profile = InputProfile(saved)
		profile.reset(.keyboard, defaults: factory)
		defaults.set(keyboard, forKey: backup)
		for (table, bindings) in profile.changes { defaults.set(bindings, forKey: table) }
		defaults.set(true, forKey: pending)
	}

	@objc static func previousKeyboard(_ defaults: UserDefaults) -> BindingArrays? {
		guard let saved = defaults.dictionary(forKey: backup) as? BindingArrays else { return nil }
		var layouts = Layout.allCases
		for layer in BindingLayer.allCases {
			guard let rows = saved[BindingDomain.key.defaultsKey(layer)] else { return nil }
			let parsed = rows.compactMap(Key.init)
			guard parsed.count == rows.count else { return nil }
			let keys = Set(parsed)
			layouts.removeAll { $0.bindings(layer) != keys }
			if layouts.isEmpty { return nil }
		}
		return saved
	}

	// Saving a different keyboard before opening the first book supersedes
	// the announcement. A mouse or Remote edit leaves it pending.
	static func willSave(_ changes: BindingArrays, to defaults: UserDefaults) {
		guard defaults.bool(forKey: pending) else { return }
		let keyboard: (BindingFields) -> Bool = { BindingDomain.key.device($0) == .keyboard }
		for key in tables {
			guard let new = changes[key], let old = defaults.array(forKey: key) as? [BindingFields] else { continue }
			if !(new.filter(keyboard) as NSArray).isEqual(to: old.filter(keyboard)) {
				dismissChanges(defaults)
				return
			}
		}
	}

	@objc static func changesPending(_ defaults: UserDefaults) -> Bool {
		defaults.bool(forKey: pending) && previousKeyboard(defaults) != nil
	}

	@objc static func dismissChanges(_ defaults: UserDefaults) {
		defaults.removeObject(forKey: pending)
	}
}
