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

		static func matching(_ keyboard: BindingArrays) -> Layout? {
			guard keyboard.count == tables.count else { return nil }
			var candidates = allCases
			for layer in BindingLayer.allCases {
				guard let rows = keyboard[BindingDomain.key.defaultsKey(layer)] else { return nil }
				let parsed = rows.compactMap(Key.init)
				guard parsed.count == rows.count else { return nil }
				let keys = Set(parsed)
				candidates.removeAll { $0.bindings(layer) != keys }
				if candidates.isEmpty { return nil }
			}
			return candidates.first
		}
	}

	private static func keyboard(_ rows: [BindingFields]) -> [BindingFields] {
		rows.filter { BindingDomain.key.device($0) == .keyboard }
	}

	// The backup is also the start of an unfinished update. Check every layer
	// before changing any of them; a third value belongs to the user.
	private struct Update {
		let original: BindingArrays
		let target: BindingArrays
		private let saved: BindingArrays

		init?(_ defaults: UserDefaults, factory: BindingArrays) {
			let destination = factory.mapValues(keyboard)
			var saved = BindingArrays()
			for table in tables {
				guard let rows = defaults.array(forKey: table) as? [BindingFields],
					  destination[table]?.isEmpty == false else { return nil }
				saved[table] = rows
			}
			let current = saved.mapValues(keyboard)
			if let backupValue = defaults.object(forKey: backup) {
				guard let previous = backupValue as? BindingArrays, let layout = Layout.matching(previous),
					  layout == Layout(defaults) || defaults.string(forKey: "Version") == "1.8.0" else { return nil }
				for table in tables {
					guard let rows = current[table] as NSArray?,
						  rows.isEqual(previous[table]) || rows.isEqual(destination[table]) else { return nil }
				}
				original = previous
			} else {
				guard let layout = Layout(defaults), layout == Layout.matching(current) else { return nil }
				original = current
			}
			self.saved = saved
			target = destination
		}

		func write(_ keyboard: BindingArrays, to defaults: UserDefaults) {
			var profile = InputProfile(saved)
			profile.reset(.keyboard, defaults: keyboard)
			for (table, bindings) in profile.changes { defaults.set(bindings, forKey: table) }
		}
	}

	@objc static func isComplete(_ defaults: UserDefaults) -> Bool {
		defaults.bool(forKey: completed)
	}

	@objc static func migrate(_ defaults: UserDefaults, factory: BindingArrays) {
		guard !isComplete(defaults) else { return }
		guard let update = Update(defaults, factory: factory) else {
			// A new install or a customized profile must never be reconsidered.
			dismissChanges(defaults)
			defaults.set(true, forKey: completed)
			return
		}
		if defaults.object(forKey: backup) == nil {
			defaults.set(update.original, forKey: backup)
			guard (defaults.dictionary(forKey: backup) as NSDictionary?)?.isEqual(update.original) == true else { return }
		}
		update.write(update.target, to: defaults)
		for table in tables {
			guard let rows = defaults.array(forKey: table) as? [BindingFields],
				  (keyboard(rows) as NSArray).isEqual(update.target[table]) else {
				// A rejected write must not leave this session with mixed controls.
				// Recheck before rolling back so concurrent edits are never replaced.
				if let partial = Update(defaults, factory: factory) {
					partial.write(partial.original, to: defaults)
				}
				return
			}
		}
		defaults.set(true, forKey: pending)
		guard defaults.bool(forKey: pending) else { return }
		defaults.set(true, forKey: completed)
	}

	@objc static func previousKeyboard(_ defaults: UserDefaults) -> BindingArrays? {
		guard let saved = defaults.dictionary(forKey: backup) as? BindingArrays, Layout.matching(saved) != nil else { return nil }
		return saved
	}

	// The Help page is also available on a fresh install, without a personal backup.
	static let reference: (version: String, bindings: [BindingFields]) = ("1.7.9", Layout.hierarchy.bindings(.base).map {
		["key": $0.text, "modifier": $0.modifiers, "action": $0.action]
	})

	// A manual keyboard change supersedes both the announcement and any retry.
	// Mouse and Remote edits leave the keyboard decision untouched.
	static func willSave(_ changes: BindingArrays, to defaults: UserDefaults) {
		let unfinished = !isComplete(defaults) && defaults.object(forKey: backup) != nil
		guard unfinished || defaults.bool(forKey: pending) else { return }
		for key in tables {
			guard let new = changes[key], let old = defaults.array(forKey: key) as? [BindingFields] else { continue }
			if !(keyboard(new) as NSArray).isEqual(to: keyboard(old)) {
				dismissChanges(defaults)
				if unfinished { defaults.set(true, forKey: completed) }
				return
			}
		}
	}

	@objc static func changesPending(_ defaults: UserDefaults) -> Bool {
		defaults.bool(forKey: pending) && isComplete(defaults) && previousKeyboard(defaults) != nil
	}

	@objc static func dismissChanges(_ defaults: UserDefaults) {
		defaults.removeObject(forKey: pending)
	}
}
