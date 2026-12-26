import Foundation

struct ShortcutMatch: Hashable {
	let action: Int32
	let value: Double?
	let reverses: Bool

	init(_ action: Int32, value: Double? = nil, reverses: Bool = false) {
		self.action = action
		self.value = value
		self.reverses = reverses
	}

	init(fields: BindingFields, action: Int32) {
		let spec = ActionSpec(domain: .key, fields: fields)
		self.init(action, value: spec.parameter?.effective(fields["value"]),
				  reverses: spec.supportsDirectionReverse && (fields["switchAction"] as? NSNumber)?.boolValue == true)
	}
}

/// Keyboard-only snapshot. Keep the source rows and their order for a lossless
/// restore. Apple Remote shares the old defaults keys, but has its own lifetime.
struct Keymap: Equatable {
	static let tables = BindingLayer.allCases.map(BindingDomain.key.defaultsKey)
	let bindings: BindingArrays

	init(_ arrays: BindingArrays) {
		var data = BindingArrays()
		for table in Self.tables {
			data[table] = arrays[table]?.filter { BindingDomain.key.device($0) == .keyboard }
		}
		bindings = data
	}

	subscript(_ layer: BindingLayer) -> [BindingFields] {
		bindings[BindingDomain.key.defaultsKey(layer)] ?? []
	}

	static func == (lhs: Keymap, rhs: Keymap) -> Bool {
		(lhs.bindings as NSDictionary).isEqual(rhs.bindings)
	}

	var isComplete: Bool { bindings.count == Self.tables.count }

	var canMigrate: Bool {
		isComplete && bindings.values.allSatisfy { $0.allSatisfy { Rule($0) != nil } }
	}

	/// Omitting a slot follows the version's standard. An edited slot holds
	/// either its ordered assignments or an explicit removal (no local rows).
	struct Slot: Hashable {
		let layer: BindingLayer
		let key: ShortcutKey

		var fields: [String: Int] {
			["layer": Int(layer.rawValue), "code": Int(key.code), "modifier": Int(key.modifiers)]
		}

		init(_ layer: BindingLayer, _ key: ShortcutKey) {
			self.layer = layer
			self.key = key
		}

		init?(_ fields: [String: Int]) {
			guard let n = fields["layer"].flatMap(Int32.init(exactly:)), let layer = BindingLayer(rawValue: n),
				  let code = fields["code"].flatMap(UInt16.init(exactly:)),
				  let modifier = fields["modifier"].flatMap(Int32.init(exactly:)), (0...31).contains(modifier) else { return nil }
			self.init(layer, ShortcutKey(code, modifier))
		}
	}

	typealias Edits = Set<Slot>

	// Older editors sorted rows across unrelated keys and sometimes wrote
	// identical duplicates. The first distinct alternative still wins.
	private var rules: [Slot: [Rule]] {
		var groups = [Slot: [Rule]]()
		for layer in BindingLayer.allCases {
			for row in self[layer] {
				guard let rule = Rule(row) else { continue }
				let slot = Slot(layer, rule.trigger)
				if groups[slot]?.contains(rule) != true { groups[slot, default: []].append(rule) }
			}
		}
		return groups
	}

	func edits(from standard: Keymap) -> Edits {
		let before = standard.rules, after = rules
		return Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
	}

	func applying(_ edits: Edits, from personal: Keymap) -> Keymap {
		guard !edits.isEmpty else { return self }
		var result = bindings
		for layer in BindingLayer.allCases {
			func edited(_ fields: BindingFields) -> Bool {
				guard let key = ShortcutKey(.decode(fields, domain: .key)) else { return false }
				return edits.contains(Slot(layer, key))
			}
			result[BindingDomain.key.defaultsKey(layer)] = self[layer].filter { !edited($0) } + personal[layer].filter(edited)
		}
		return Keymap(result)
	}

	/// Ordered lookup is shared by the reader, menu, reference and migration.
	/// A disabled override still consumes the key and shadows its fallback.
	static func ordered(_ arrays: BindingArrays, layer: BindingLayer) -> [BindingFields] {
		let base = arrays[BindingDomain.key.defaultsKey(.base)] ?? []
		return layer == .base ? base : (arrays[BindingDomain.key.defaultsKey(layer)] ?? []) + base
	}

	struct Context {
		var readFromLeft = false
		var surface: InputTriggerKind = .keyboard
		var undo = false
		var redo = false

		func permits(_ key: ShortcutKey) -> Bool {
			guard (0...31).contains(key.modifiers), key.code != 27,
				  InputTrigger.eventCode(key.code, device: .keyboard, surface: surface) == key.code,
				  !key.claimedByMenu(undo: undo, redo: redo) else { return false }
			return surface != .thumbnail || !key.selectsGridNumber(hasBinding: true)
		}
	}

	struct Effective {
		let key: ShortcutKey
		let fields: BindingFields
		let action: Int32
		var match: ShortcutMatch { ShortcutMatch(fields: fields, action: action) }
	}

	/// Menus can stop at their preferred equivalent without materializing a
	/// second map. Only the winning row is eligible for presentation.
	static func visit(_ rows: [BindingFields], context: Context, until stop: (Effective) -> Bool) {
		var used = Set<ShortcutKey>()
		for fields in rows {
			guard let key = ShortcutKey(binding: fields), used.insert(key).inserted else { continue }
			let lookup = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
			guard case .matchedExecutable(_, let action) = lookup.result(fields, fields: fields, context: context) else { continue }
			if stop(Effective(key: key, fields: fields, action: action)) { break }
		}
	}

	static func effective(_ rows: [BindingFields], context: Context = Context()) -> [Effective] {
		var result: [Effective] = []
		visit(rows, context: context) { result.append($0); return false }
		return result
	}

	typealias Actions = [ShortcutKey: ShortcutMatch]

	func actions(in layer: BindingLayer) -> Actions {
		let active = Self.effective(Self.ordered(bindings, layer: layer))
		return Dictionary(uniqueKeysWithValues: active.map { ($0.key, $0.match) })
	}
}

extension Keymap {
	struct Rule: Hashable {
		let text: String
		let modifiers: Int
		let action: Int
		let value: Double?
		var trigger: ShortcutKey { ShortcutKey(text.utf16.first!, Int32(modifiers)) }
		var fields: BindingFields {
			var row: BindingFields = ["key": text, "modifier": modifiers, "action": action]
			if let value { row["value"] = value }
			if reversible { row["switchAction"] = true }
			return row
		}
		let reversible: Bool

		init(_ text: String, _ modifiers: Int, _ action: Int, _ value: Int? = nil, reverse: Bool = false) {
			self.text = text
			self.modifiers = modifiers
			self.action = action
			self.value = value.map(Double.init)
			self.reversible = reverse
		}

		init?(_ fields: BindingFields) {
			guard let text = fields["key"] as? String, text.utf16.count == 1,
				  let modifiers = fields["modifier"] as? Int, let action = fields["action"] as? Int,
				  (0...31).contains(modifiers), (0...58).contains(action),
				  fields["value"] == nil || (fields["value"] as? NSNumber)?.doubleValue.isFinite == true,
				  fields["switchAction"] == nil || fields["switchAction"] is Bool,
				  fields.keys.allSatisfy({ ["key", "keyname", "modifier", "action", "value", "switchAction"].contains($0) })
			else { return nil }
			self.text = text
			self.modifiers = modifiers
			self.action = action
			self.value = (fields["value"] as? NSNumber)?.doubleValue
			self.reversible = fields["switchAction"] as? Bool ?? false
		}
	}

	// Keep the historical defaults independent of future changes to the factory layout.
	enum Legacy: Int, Comparable, CaseIterable {
		case original = 0, fullscreen = 1, switchback = 2, hierarchy = 3, commandOnly = 4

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

		func bindings(_ layer: BindingLayer) -> Set<Rule> {
			let up = "\u{f700}", down = "\u{f701}", left = "\u{f702}", right = "\u{f703}"
			if layer != .base {
				var keys = [Rule("\u{f72c}", 0, 24), Rule("\u{f72d}", 0, 25), Rule(" ", 1, 26), Rule(" ", 0, 27),
							Rule("\u{f729}", 0, 28), Rule("\u{f72b}", 0, 29), Rule(up, 0, 30, 20), Rule(down, 0, 31, 20)]
				if layer == .mode3 { keys += [Rule(left, 0, 32, 20), Rule(right, 0, 33, 20)] }
				return Set(keys)
			}
			var keys = [Rule(" ", 0, 0), Rule(" ", 1, 1), Rule("c", 0, 6), Rule("d", 0, 7), Rule("a", 0, 10),
						Rule("s", 0, 11), Rule("p", 0, 12), Rule("\t", 0, 13, 10), Rule("\u{19}", 1, 14, 10),
						Rule("w", 0, 15), Rule("q", 0, 16), Rule("g", 0, 17), Rule("t", 0, 18), Rule("r", 0, 19),
						Rule("o", 0, 20), Rule("l", 0, 34), Rule("\u{3}", 8, 21), Rule("\r", 0, 21)]
			for (i, text) in ["z", "x", "Z", "X", "z", "x"].enumerated() {
				keys += [Rule(text, i / 2, i, reverse: true), Rule(i % 2 == 0 ? left : right, i / 2, i, reverse: true)]
			}
			for n in 0...9 { keys.append(Rule(String(n), 0, 39, 10 * n)) }
			if self >= .fullscreen { keys.append(Rule("f", 0, 49)) }
			if self >= .switchback { keys += [Rule("b", 2, 53), Rule("b", 0, 54)] }
			if self >= .hierarchy {
				keys += [Rule(down, 0, 8), Rule(up, 0, 9), Rule(down, 1, 35), Rule(up, 1, 36),
						 Rule(up, 2, 55), Rule(down, 2, 56), Rule(down, 16, 57), Rule(up, 16, 58)]
				if self == .hierarchy { keys.append(Rule("\u{7f}", 0, 58)) }
			} else {
				keys += [Rule(down, 0, 6), Rule(up, 0, 7), Rule("c", 4, 8), Rule(down, 4, 8),
						 Rule("d", 4, 9), Rule(up, 4, 9), Rule("C", 5, 35), Rule(down, 5, 35),
						 Rule("D", 5, 36), Rule(up, 5, 36)]
			}
			return Set(keys)
		}

		var keymap: Keymap {
			var arrays = BindingArrays()
			for layer in BindingLayer.allCases {
				let keys = bindings(layer).sorted { ($0.text, $0.modifiers) < ($1.text, $1.modifiers) }
				arrays[BindingDomain.key.defaultsKey(layer)] = keys.map(\.fields)
			}
			return Keymap(arrays)
		}

		/// The automatic beta check overwrote the original release number even
		/// when it left every customized key in place. Compare those keyboards
		/// against the shipped baselines, preferring the documented beta layout
		/// on a tie. Absent new keys alone are not evidence of an old install.
		func beforeBeta(_ current: Keymap, standard: Keymap) -> Legacy? {
			let personal = current.rules, modern = standard.rules
			let slots = Set(personal.keys)
			let candidates = [self, .switchback, .fullscreen, .original].map { version in
				let rules = version.keymap.rules
				let differences = slots.union(rules.keys).filter { personal[$0] != rules[$0] }.count
				return (version, rules, differences)
			}
			guard let (version, old, _) = candidates.min(by: { $0.2 < $1.2 }) else { return nil }
			var evidence = 0
			for (slot, rules) in personal where old[slot] != modern[slot] {
				if rules == old[slot] { evidence += 1 }
				if rules == modern[slot] { evidence -= 1 }
			}
			return evidence > 0 ? version : nil
		}

		static func matching(_ keyboard: BindingArrays) -> Legacy? {
			guard keyboard.count == tables.count else { return nil }
			var candidates = allCases
			for layer in BindingLayer.allCases {
				guard let rows = keyboard[BindingDomain.key.defaultsKey(layer)] else { return nil }
				let parsed = rows.compactMap(Rule.init)
				guard parsed.count == rows.count else { return nil }
				let keys = Set(parsed)
				candidates.removeAll { $0.bindings(layer) != keys }
				if candidates.isEmpty { return nil }
			}
			return candidates.first
		}
	}
}
