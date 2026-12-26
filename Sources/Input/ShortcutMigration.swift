import Foundation

/// A three-way merge of two standards and the user's assignments. It is
/// independent of version detection, persistence and the presentation of choices.
extension Keymap {
	struct Conflict {
		let key: ShortcutKey
		struct Choice: Equatable {
			let current: ShortcutMatch?
			let standard: ShortcutMatch
		}
		let choices: [BindingLayer: Choice]

		func change(in mode: ViewerMode) -> Choice? {
			choices[BindingLayer.resolve(for: .keyboard, viewerMode: mode)]
		}
	}

	enum Decision: Equatable {
		case carryOver(replacing: Set<ShortcutKey>)
		case useDefaults
	}

	struct Merge {
		let original: BindingArrays
		let standard: BindingArrays
		let conflicts: [Conflict]
		let customizations: Edits
		var customized: Bool { !customizations.isEmpty }
		private let retained: Edits
		private let replaceable: Edits
		private let carried: Keymap

		init?(previous: Keymap, personal: Keymap, incoming: Keymap, explicit: Edits = []) {
			guard previous.canMigrate, personal.canMigrate, incoming.canMigrate,
				  incoming.bindings.values.allSatisfy({ !$0.isEmpty }) else { return nil }
			original = personal.bindings
			standard = incoming.bindings
			let edits = personal.edits(from: previous).union(explicit)
			customizations = edits

			// A custom common key is also used wherever the user has no local
			// override, including overrides the user deliberately removed.
			let common = edits.filter { $0.layer == .base }.map(\.key)
			var inherited = Edits()
			for layer in BindingLayer.allCases where layer != .base {
				let local = Set(personal[layer].compactMap { ShortcutKey(.decode($0, domain: .key)) })
				for key in common where !local.contains(key) { inherited.insert(Slot(layer, key)) }
			}
			let keep = edits.union(inherited)
			retained = keep
			let current = incoming.applying(keep, from: personal)
			carried = current

			// A key conflicts only when the new default also changed. Explicit
			// overrides unrelated to the conflict survive either choice.
			var replace = Edits()
			for layer in BindingLayer.allCases {
				let old = previous.actions(in: layer), new = incoming.actions(in: layer)
				let mine = current.actions(in: layer)
				for slot in keep where slot.layer == layer {
					let key = slot.key
					if let action = new[key], action != old[key], action != mine[key] { replace.insert(slot) }
				}
			}
			for slot in inherited where replace.contains(Slot(.base, slot.key)) {
				replace.insert(slot)
			}
			replaceable = replace

			// Compare the two actual outcomes. A changed common key may affect
			// multiple modes, or none where a local assignment wins.
			let alternate = incoming.applying(keep.subtracting(replace), from: personal)
			let keys = Set(replace.map(\.key))
			var differences = [ShortcutKey: [BindingLayer: Conflict.Choice]]()
			for layer in BindingLayer.allCases {
				let left = current.actions(in: layer), right = alternate.actions(in: layer)
				for key in keys {
					guard let next = right[key], left[key] != next else { continue }
					differences[key, default: [:]][layer] = Conflict.Choice(current: left[key], standard: next)
				}
			}
			conflicts = differences.map { Conflict(key: $0.key, choices: $0.value) }
				.sorted { ($0.key.code, $0.key.modifiers) < ($1.key.code, $1.key.modifiers) }
		}

		func selection(for decision: Decision) -> (active: Keymap, edits: Edits) {
			guard case .carryOver(let keys) = decision else { return (Keymap(standard), []) }
			let active = Keymap(merged(replacing: keys))
			let preserved = retained.subtracting(replaceable.filter { keys.contains($0.key) })
			// Remember an explicit preference even if it now equals the standard.
			let assigned = customizations.intersection(preserved)
			return (active, assigned.union(active.edits(from: Keymap(standard))))
		}

		func bindings(for decision: Decision) -> BindingArrays {
			switch decision {
			case .carryOver(let keys): return merged(replacing: keys)
			case .useDefaults: return standard
			}
		}

		func merged(replacing keys: Set<ShortcutKey> = []) -> BindingArrays {
			guard !keys.isEmpty else { return carried.bindings }
			let discarded = replaceable.filter { keys.contains($0.key) }
			return Keymap(standard).applying(retained.subtracting(discarded), from: Keymap(original)).bindings
		}
	}
}

/// First launch and Settings present the same selection and commit a revision.
@objc final class ShortcutMigration: NSObject {
	static let tables = Keymap.tables
	static let completed = "DidCheckNavigationShortcuts"
	static let backup = "KeyboardBeforeNavigationShortcuts"
	static let pending = "ShowNavigationShortcutChanges"

	static func keyboard(_ arrays: BindingArrays) -> BindingArrays { Keymap(arrays).bindings }

	static func history(_ defaults: UserDefaults) -> Keymap.History? { KeymapStore(defaults).history }

	@objc static func previousKeyboard(_ defaults: UserDefaults) -> BindingArrays? {
		history(defaults)?.original
	}

	@objc static func activeBindings(_ defaults: UserDefaults) -> BindingArrays {
		KeymapStore(defaults).activeRows
	}

	static let reference = (version: "1.7.9", keymap: Keymap.Legacy.hierarchy.keymap)
	let plan: Keymap.Merge
	private let initial: Keymap
	private let legacy: Keymap.Legacy

	private init(plan: Keymap.Merge, initial: Keymap, legacy: Keymap.Legacy) {
		self.plan = plan
		self.initial = initial
		self.legacy = legacy
	}

	@objc static func isComplete(_ defaults: UserDefaults) -> Bool {
		defaults.bool(forKey: completed) && !KeymapStore(defaults).hasPendingWrite
	}

	// Once defaults have been filled, a new install or an unrecognized
	// profile has its own revision. A later version bump cannot turn an old
	// "checked" flag into a migration offer for this keyboard.
	@objc static func adoptInstalledBindings(_ defaults: UserDefaults, factory: BindingArrays) {
		let store = KeymapStore(defaults)
		guard !store.hasRecord, !store.hasPendingWrite, defaults.object(forKey: backup) == nil,
			  defaults.bool(forKey: completed) else { return }
		let rows = store.legacyRows
		guard Keymap(rows).canMigrate, Keymap(factory).canMigrate else { return }
		let initial = store.snapshot(for: rows, factory: factory)
		_ = store.save(initial, from: initial.active)
	}

	// Called before missing tables are filled or the app version is advanced.
	@objc static func prepare(_ defaults: UserDefaults, factory: BindingArrays) -> ShortcutMigration? {
		let store = KeymapStore(defaults)
		if store.hasRecord || store.hasPendingWrite { store.rebuildMissingTables(factory: factory) }
		if store.hasPendingWrite {
			store.recover()
			return nil
		}
		if store.hasRecord { return nil }

		func skip() -> ShortcutMigration? {
			defaults.removeObject(forKey: pending)
			defaults.set(true, forKey: completed)
			return nil
		}
		let current = Keymap(store.legacyRows), standard = Keymap(factory)
		guard current.canMigrate, standard.canMigrate else { return skip() }
		let generation = Keymap.Legacy(defaults)
		let checked = defaults.bool(forKey: completed)
		let version = defaults.string(forKey: "Version") ?? ""
		let original: BindingArrays
		let legacy: Keymap.Legacy

		if defaults.object(forKey: backup) != nil {
			guard let old = store.history else { return skip() }
			let untouched = (current.bindings as NSDictionary).isEqual(standard.bindings)
			let interrupted = !checked && (old.legacy == generation || version == "1.8.0") &&
				tables.allSatisfy { table in
					guard let rows = current.bindings[table] as NSArray? else { return false }
					return rows.isEqual(old.original[table]) || rows.isEqual(standard.bindings[table])
				}
			if !interrupted && !(checked && defaults.bool(forKey: pending) && untouched) {
				// Freeze the beta's inferred state once, before any normal edit.
				let edits = current.edits(from: old.usingPrevious ? old.legacy.keymap : standard)
				_ = store.save(Keymap.Revision(current, edits: edits, history: old), from: current)
				return nil
			}
			original = old.original
			legacy = old.legacy
		} else {
			if checked {
				let beta = version == "1.8.0" ? .hierarchy : generation
				guard version.hasPrefix("1.8.0b") || version == "1.8.0",
					  let source = beta?.beforeBeta(current, standard: standard) else { return nil }
				legacy = source
			} else {
				guard let generation else { return skip() }
				legacy = generation
			}
			original = current.bindings
		}
		guard let plan = Keymap.Merge(previous: legacy.keymap, personal: Keymap(original), incoming: standard) else { return skip() }
		return ShortcutMigration(plan: plan, initial: current, legacy: legacy)
	}

	@discardableResult
	func choose(_ decision: Keymap.Decision, in defaults: UserDefaults) -> Bool {
		let store = KeymapStore(defaults)
		guard !store.hasRecord, !store.hasPendingWrite else { return false }
		let history = Keymap.History(legacy: legacy, original: plan.original, usingPrevious: false)
		let selection = plan.selection(for: decision)
		let target = Keymap.Revision(selection.active, edits: selection.edits, history: history)
		return store.save(target, from: initial, retry: true)
	}
}
