import Foundation

extension Keymap {
	struct History {
		let legacy: Legacy
		let original: BindingArrays
		var usingPrevious: Bool

		init(legacy: Legacy, original: BindingArrays, usingPrevious: Bool) {
			self.legacy = legacy
			self.original = original
			self.usingPrevious = usingPrevious
		}

		init?(_ fields: [String: Any]) {
			guard let raw = fields["generation"] as? Int, let legacy = Legacy(rawValue: raw),
				  let original = fields["original"] as? BindingArrays, Keymap(original).canMigrate,
				  (Keymap(original).bindings as NSDictionary).isEqual(original),
				  let usingPrevious = fields["usingPrevious"] as? Bool else { return nil }
			self.init(legacy: legacy, original: original, usingPrevious: usingPrevious)
		}

		var fields: [String: Any] {
			["generation": legacy.rawValue, "original": original, "usingPrevious": usingPrevious]
		}

		func plan(for arrays: BindingArrays, factory: BindingArrays, explicit: Edits = []) -> Merge? {
			guard usingPrevious else { return nil }
			return Merge(previous: legacy.keymap, personal: Keymap(arrays), incoming: Keymap(factory), explicit: explicit)
		}
	}

	/// One committed keyboard revision. The original snapshot belongs to the
	/// update, so restoring, editing and reapplying never move that snapshot.
	struct Revision {
		let active: Keymap
		let edits: Edits
		let history: Keymap.History?

		init(_ active: Keymap, edits: Edits, history: Keymap.History?) {
			self.active = active
			self.edits = edits
			self.history = history
		}

		var fields: [String: Any] {
			var data = history?.fields ?? [:]
			data["schema"] = 1
			data["standard"] = history?.usingPrevious == true ? "previous" : "1.8"
			data["active"] = active.bindings
			data["edits"] = edits.sorted {
				($0.layer.rawValue, $0.key.code, $0.key.modifiers) < ($1.layer.rawValue, $1.key.code, $1.key.modifiers)
			}.map(\.fields)
			return data
		}

		init?(_ fields: [String: Any]) {
			guard fields["schema"] as? Int == 1, let rows = fields["active"] as? BindingArrays,
				  let slots = fields["edits"] as? [[String: Int]] else { return nil }
			active = Keymap(rows)
			edits = Set(slots.compactMap(Slot.init))
			history = Keymap.History(fields)
			guard active.isComplete, (active.bindings as NSDictionary).isEqual(rows), edits.count == slots.count,
				  history != nil || ["original", "generation", "usingPrevious"].allSatisfy({ fields[$0] == nil }),
				  fields["standard"] as? String == (history?.usingPrevious == true ? "previous" : "1.8") else { return nil }
		}
	}
}

/// The only writer for keyboard edits. A single record publishes the active
/// bindings, their intent and the restore point. The older arrays remain
/// available to previous releases and also contain Apple Remote assignments.
struct KeymapStore {
	private let defaults: UserDefaults
	private static let record = "KeyboardTransition18"
	private static let journal = "PendingKeyboardTransition18"

	init(_ defaults: UserDefaults) { self.defaults = defaults }

	var hasRecord: Bool { defaults.object(forKey: Self.record) != nil }
	var hasPendingWrite: Bool { defaults.object(forKey: Self.journal) != nil }
	var revision: Keymap.Revision? { defaults.dictionary(forKey: Self.record).flatMap(Keymap.Revision.init) }

	var legacyRows: BindingArrays {
		var result = BindingArrays()
		for table in Keymap.tables { result[table] = defaults.array(forKey: table) as? [BindingFields] }
		return result
	}

	private func combined(_ rows: BindingArrays, keyboard: Keymap) -> BindingArrays {
		var profile = InputProfile(rows)
		profile.reset(.keyboard, defaults: keyboard.bindings)
		return profile.arrays
	}

	/// A committed revision also survives a missing legacy defaults key.
	/// Recreate only absent tables, leaving empty tables and other devices alone.
	func rebuildMissingTables(factory: BindingArrays) {
		let missing = Keymap.tables.filter { defaults.object(forKey: $0) == nil }
		guard !missing.isEmpty, let map = revision?.active ?? pending?.from else { return }
		let tables = combined(factory, keyboard: map)
		_ = publish(rows: tables.filter { missing.contains($0.key) }, revision: nil)
	}

	var activeRows: BindingArrays {
		let rows = legacyRows
		if let active = revision?.active {
			if active == Keymap(rows) { return rows }
			return combined(rows, keyboard: active)
		}
		if let pending { return combined(rows, keyboard: pending.prior(to: Keymap(rows))) }
		return rows
	}

	var history: Keymap.History? {
		if hasRecord {
			guard let fields = defaults.dictionary(forKey: Self.record) else { return nil }
			if fields["schema"] == nil { return Keymap.History(fields) }
			return Keymap.Revision(fields)?.history
		}
		if let pending, var origin = pending.next.history {
			origin.usingPrevious = pending.sourceWasPrevious
			return origin
		}
		// This inference is confined to importing automatic beta updates.
		guard let old = defaults.dictionary(forKey: ShortcutMigration.backup) as? BindingArrays,
			  let version = Keymap.Legacy.matching(old) else { return nil }
		let previous = Keymap(legacyRows).edits(from: Keymap(old)).isEmpty
		return Keymap.History(legacy: version, original: old, usingPrevious: previous)
	}

	func snapshot(for rows: BindingArrays, factory: BindingArrays) -> Keymap.Revision {
		if let revision { return revision }
		let active = Keymap(rows)
		let history = self.history
		let baseline: Keymap
		if let history, history.usingPrevious { baseline = history.legacy.keymap }
		else { baseline = Keymap(factory) }
		let edits = baseline.isComplete ? active.edits(from: baseline) : []
		return Keymap.Revision(active, edits: edits, history: history)
	}

	private struct Pending {
		let from: Keymap
		let next: Keymap.Revision
		let sourceWasPrevious: Bool

		var fields: [String: Any] {
			["from": from.bindings, "to": next.active.bindings, "history": next.fields, "sourceWasPrevious": sourceWasPrevious]
		}

		init(from: Keymap, next: Keymap.Revision, sourceWasPrevious: Bool) {
			self.from = from
			self.next = next
			self.sourceWasPrevious = sourceWasPrevious
		}

		init?(_ fields: [String: Any]) {
			guard let previous = fields["from"] as? BindingArrays, let target = fields["to"] as? BindingArrays,
				  let saved = fields["history"] as? [String: Any] else { return nil }
			from = Keymap(previous)
			guard from.isComplete else { return nil }
			if let revision = Keymap.Revision(saved) {
				guard (revision.active.bindings as NSDictionary).isEqual(target) else { return nil }
				next = revision
			} else {
				// A confirmed selection from the first version of the migration UI.
				guard saved["schema"] == nil, let history = Keymap.History(saved),
					  from.canMigrate, Keymap(target).canMigrate else { return nil }
				next = Keymap.Revision(Keymap(target), edits: [], history: history)
			}
			if let source = fields["sourceWasPrevious"] as? Bool { sourceWasPrevious = source }
			else {
				// Only pre-revision journals lacked an explicit source state.
				if let origin = next.history { sourceWasPrevious = from == Keymap(origin.original) }
				else { sourceWasPrevious = false }
			}
		}

		/// Restore the last complete keyboard, retaining changes to a table
		/// which neither side of our interrupted write could have produced.
		func prior(to current: Keymap) -> Keymap {
			var result = from.bindings
			for key in Keymap.tables {
				guard let rows = current.bindings[key], !(rows as NSArray).isEqual(next.active.bindings[key]) else { continue }
				result[key] = rows
			}
			return Keymap(result)
		}
	}

	private var pending: Pending? { defaults.dictionary(forKey: Self.journal).flatMap(Pending.init) }

	/// Acknowledge a commit only after reading back every changed value. If
	/// any write fails, undo just our writes, leaving later edits untouched.
	private func publish(rows: BindingArrays, revision: Keymap.Revision?) -> Bool {
		var previous = [(key: String, value: Any?, written: NSObject)]()
		func write(_ value: NSObject, _ key: String) -> Bool {
			let before = defaults.object(forKey: key)
			if value.isEqual(before) { return true }
			if key == ShortcutMigration.completed { defaults.set(true, forKey: key) }
			else { defaults.set(value, forKey: key) }
			guard value.isEqual(defaults.object(forKey: key)) else { return false }
			previous.append((key, before, value))
			return true
		}
		func rollback() {
			for (key, value, written) in previous.reversed() where written.isEqual(defaults.object(forKey: key)) {
				if let value { defaults.set(value, forKey: key) }
				else { defaults.removeObject(forKey: key) }
			}
		}

		for (key, value) in rows.sorted(by: { $0.key < $1.key }) {
			guard write(value as NSArray, key) else { rollback(); return false }
		}
		if let revision {
			guard Keymap(legacyRows) == revision.active,
				  write(NSNumber(value: true), ShortcutMigration.completed),
				  write(revision.fields as NSDictionary, Self.record) else { rollback(); return false }
			defaults.removeObject(forKey: ShortcutMigration.pending)
			defaults.removeObject(forKey: Self.journal)
		}
		return true
	}

	// Do not let a stale writer or an unknown schema move the restore point.
	private func accepts(_ next: Keymap.Revision) -> Bool {
		if let old = history {
			guard let new = next.history, old.legacy == new.legacy,
				  (old.original as NSDictionary).isEqual(new.original) else { return false }
			return true
		}
		return !hasRecord || revision != nil
	}

	@discardableResult
	func recover() -> Bool {
		guard let pending, accepts(pending.next) else { return false }
		let rows = legacyRows
		let current = Keymap(rows)
		guard current.isComplete else { return false }
		if let committed = revision, committed.active != pending.from && committed.active != pending.next.active {
			return false
		}
		let prior = pending.prior(to: current)
		if prior != pending.from {
			// A third value cancels the replay. Never combine another editor's
			// work with only half of a confirmed change.
			let edits = (revision?.edits ?? []).union(prior.edits(from: pending.from))
			let saved = Keymap.Revision(prior, edits: edits, history: history)
			return publish(rows: combined(rows, keyboard: prior), revision: saved)
		}
		return publish(rows: combined(rows, keyboard: pending.next.active), revision: pending.next)
	}

	/// The first launch can retry an explicitly confirmed update on restart.
	/// An unsuccessful Settings save is rolled back and never silently reapplied.
	func save(_ next: Keymap.Revision, from: Keymap, changes: BindingArrays = [:], retry: Bool = false) -> Bool {
		guard from.isComplete, next.active.isComplete, accepts(next), !hasPendingWrite || pending != nil,
			  from == Keymap(activeRows) else { return false }
		let rows = legacyRows
		guard from == Keymap(rows) else { return false }
		let before = defaults.dictionary(forKey: Self.journal)
		let transaction = Pending(from: from, next: next, sourceWasPrevious: history?.usingPrevious ?? retry).fields
		defaults.set(transaction, forKey: Self.journal)
		guard (transaction as NSDictionary).isEqual(defaults.object(forKey: Self.journal)) else { return false }
		let target = combined(rows, keyboard: next.active).merging(changes) { _, edited in edited }
		if publish(rows: target, revision: next) { return true }
		if !retry, from == Keymap(legacyRows) {
			if let before { defaults.set(before, forKey: Self.journal) }
			else { defaults.removeObject(forKey: Self.journal) }
		}
		return false
	}

	/// A remote edit shares a defaults array with keyboard bindings. Merge
	/// only devices the user actually edited, and refuse stale drafts.
	func commit(_ draft: Draft) -> Bool {
		let profile = draft.profile
		let changes = profile.changes
		let stored = legacyRows
		let before = draft.initial.active
		// An uninitialized store can also be used to export a subset of input
		// tables. A partial export must never replace a saved keyboard revision.
		if stored.isEmpty && !hasRecord && !hasPendingWrite && history == nil {
			return publish(rows: changes, revision: nil)
		}
		guard before == Keymap(profile.initial) else { return false }
		let changedKeyboard = draft.changedSelection || before != Keymap(profile.arrays)
		var extras = BindingArrays()
		for (key, rows) in changes {
			let initial = profile.initial[key] ?? []
			if Keymap.tables.contains(key) {
				func remote(_ rows: [BindingFields]) -> NSArray {
					rows.filter { BindingDomain.key.device($0) == .remote } as NSArray
				}
				if remote(rows).isEqual(remote(initial)) { continue }
				guard let current = stored[key], (initial as NSArray).isEqual(current) else { return false }
			} else {
				guard (initial as NSArray).isEqual(defaults.array(forKey: key) ?? []) else { return false }
			}
			extras[key] = rows
		}
		guard changedKeyboard else { return publish(rows: extras, revision: nil) }
		if let committed = revision {
			guard committed.edits == draft.initial.edits,
				  committed.history?.usingPrevious == draft.initial.history?.usingPrevious else { return false }
		}
		return save(draft.revision, from: before, changes: extras)
	}
}
