import Foundation

typealias BindingArrays = [String: [BindingFields]]

struct BindingEntry {
	let id: UUID
	let domain: BindingDomain
	let layer: BindingLayer
	let originalIndex: Int
	let original: BindingFields
	var fields: BindingFields

	init(domain: BindingDomain, layer: BindingLayer, index: Int, fields: BindingFields, id: UUID = UUID()) {
		self.id = id
		self.domain = domain
		self.layer = layer
		originalIndex = index
		original = fields
		self.fields = fields
	}

	var device: InputDevice { domain.device(fields) }
	var trigger: InputTrigger { .decode(fields, domain: domain) }
	var spec: ActionSpec { ActionSpec(domain: domain, fields: fields) }
	var switchAction: Bool { (fields["switchAction"] as? NSNumber)?.boolValue ?? false }
	var group: BindingGroup { BindingGroup(action: spec.action, value: spec.parameter?.effective(fields["value"])) }

	// Legacy shortcuts can be kept, removed or moved to a free key. Do not
	// create a new override that stops working as soon as Undo becomes active.
	func canAssign(replacing source: BindingEntry? = nil) -> Bool {
		if lookup.fixedClick != nil { return false }
		guard let key = ShortcutKey(trigger), key.claimedByMenu(undo: true, redo: true) else { return true }
		return source?.layer == layer && source?.trigger == trigger && source?.spec.code == spec.code
	}

	func applying(_ changes: BindingFields) -> BindingEntry? {
		var result = self
		for (field, value) in changes {
			result.fields[field] = value is NSNull ? nil : value
		}
		return result.canAssign(replacing: self) ? result : nil
	}
}

struct BindingGroup: Hashable {
	let action: ActionSpec.Action
	let value: Double?
}

struct InputProfile {
	let initial: BindingArrays
	private var rows: [String: [BindingEntry]] = [:]

	init(_ arrays: BindingArrays) {
		initial = arrays
		for domain in BindingDomain.allCases {
			for layer in BindingLayer.allCases {
				let key = domain.defaultsKey(layer)
				rows[key] = arrays[key]?.enumerated().map {
					BindingEntry(domain: domain, layer: layer, index: $0.offset, fields: $0.element)
				}
			}
		}
	}

	var arrays: BindingArrays { rows.mapValues { $0.map(\.fields) } }
	var changes: BindingArrays {
		arrays.filter { key, value in
			!(value as NSArray).isEqual(to: initial[key] ?? [])
		}
	}
	var hasChanges: Bool { !changes.isEmpty }

	func entries(_ domain: BindingDomain, _ layer: BindingLayer) -> [BindingEntry] {
		let saved = rows[domain.defaultsKey(layer)] ?? []
		// Keep legacy mouse assignments intact on disk, outside the editable list.
		return domain == .mouse ? saved.filter { $0.lookup.fixedClick == nil } : saved
	}
}

extension InputProfile {
	func resolve(_ lookup: BindingLookup, kind: InputTriggerKind, mode: ViewerMode,
				 readFromLeft: Bool = false) -> BindingResult<BindingEntry> {
		var result: BindingResult<BindingEntry> = .noMatch
		BindingLookup.search(kind: kind, mode: mode, modifier: lookup.modifier) { layer, modifier in
			let query = BindingLookup(domain: lookup.domain, code: lookup.code, modifier: modifier)
			let candidates = rows[lookup.domain.defaultsKey(layer)] ?? []
			if kind == .dragScroll {
				guard let entry = candidates.first(where: { query.matchesScroll($0.fields) }) else { return false }
				result = .matchedExecutable(entry, 41)
			} else {
				result = query.resolve(candidates, context: .init(readFromLeft: readFromLeft, surface: kind),
									   fixed: { $0 }, fields: \.fields)
			}
			return result.entry != nil
		}
		return result
	}

	// Preserve the first occurrence order of both groups and chips.
	func groups(_ device: InputDevice, layer: BindingLayer) -> [[BindingEntry]] {
		var indices: [BindingGroup: Int] = [:]
		var groups: [[BindingEntry]] = []
		for entry in entries(device == .mouse ? .mouse : .key, layer) where entry.device == device {
			let group = entry.group
			if let index = indices[group] {
				groups[index].append(entry)
			} else {
				indices[group] = groups.count
				groups.append([entry])
			}
		}
		return groups
	}
}

extension InputProfile {
	private func location(_ id: UUID) -> (String, Int)? {
		for (key, entries) in rows {
			if let index = entries.firstIndex(where: { $0.id == id && $0.lookup.fixedClick == nil }) { return (key, index) }
		}
		return nil
	}

	// Replacement is an edit of the selected conflict. NSNull explicitly removes a field.
	@discardableResult
	mutating func edit(_ id: UUID, changes: BindingFields) -> Bool {
		guard let (key, index) = location(id), let updated = rows[key]?[index].applying(changes) else { return false }
		rows[key]![index] = updated
		return true
	}

	@discardableResult
	mutating func remove(_ id: UUID) -> Bool {
		guard let (key, index) = location(id) else { return false }
		rows[key]!.remove(at: index)
		return true
	}

	@discardableResult
	mutating func append(_ fields: BindingFields, domain: BindingDomain, layer: BindingLayer) -> UUID? {
		let key = domain.defaultsKey(layer)
		let entry = BindingEntry(domain: domain, layer: layer, index: rows[key]?.count ?? 0, fields: fields)
		guard entry.canAssign() else { return nil }
		rows[key, default: []].append(entry)
		return entry.id
	}

	mutating func overrideBase(_ id: UUID, in layer: BindingLayer, changes: BindingFields) -> UUID? {
		guard layer != .base, let (key, index) = location(id), let source = rows[key]?[index],
			  source.layer == .base, let updated = source.applying(changes) else { return nil }
		return append(updated.fields, domain: source.domain, layer: layer)
	}

	mutating func reset(_ device: InputDevice, defaults: BindingArrays) {
		let domain: BindingDomain = device == .mouse ? .mouse : .key
		for layer in BindingLayer.allCases {
			let key = domain.defaultsKey(layer)
			var replacements = (defaults[key] ?? []).filter { domain.device($0) == device }.makeIterator()
			var updated: [BindingEntry] = []
			func insert(_ fields: BindingFields) {
				updated.append(BindingEntry(domain: domain, layer: layer, index: updated.count, fields: fields))
			}
			for entry in entries(domain, layer) {
				if entry.device != device { updated.append(entry) }
				else if let fields = replacements.next() { insert(fields) }
			}
			while let fields = replacements.next() { insert(fields) }
			if !updated.isEmpty || rows[key] != nil { rows[key] = updated }
		}
	}
}

// The selected standard and the edits to it travel with the unsaved rows.
// Reset, restore and reapply can be composed before the same Settings OK.
struct Draft {
	var profile: InputProfile
	let initial: Keymap.Revision
	private(set) var selected: Keymap.Revision

	init(_ profile: InputProfile, saved: Keymap.Revision? = nil) {
		self.profile = profile
		initial = saved ?? Keymap.Revision(Keymap(profile.initial), edits: [], history: nil)
		selected = initial
	}

	var changedSelection: Bool {
		initial.history?.usingPrevious != selected.history?.usingPrevious || initial.edits != selected.edits
	}

	var hasChanges: Bool { changedSelection || profile.hasChanges }

	var revision: Keymap.Revision {
		let active = Keymap(profile.arrays)
		let edits = selected.edits.union(active.edits(from: selected.active))
		return Keymap.Revision(active, edits: edits, history: selected.history)
	}

	mutating func select(_ map: Keymap, edits: Keymap.Edits, usingPrevious: Bool) {
		var history = initial.history
		history?.usingPrevious = usingPrevious
		selected = Keymap.Revision(map, edits: edits, history: history)
		profile.reset(.keyboard, defaults: map.bindings)
	}
}

enum CaptureState { case idle, listening(InputDevice) }
enum InputEditSession { case idle, editing(Draft, CaptureState) }

@objc final class InputBindingEditor: NSObject {
	private(set) var session: InputEditSession = .idle

	private var draft: Draft? {
		guard case .editing(let draft, _) = session else { return nil }
		return draft
	}

	var profile: InputProfile? { draft?.profile }
	var history: Keymap.History? { draft?.selected.history }

	@objc func begin(_ arrays: BindingArrays) {
		session = .editing(Draft(InputProfile(arrays)), .idle)
	}

	func loadHistory(_ defaults: UserDefaults, factory: BindingArrays = [:]) {
		guard case .editing(let draft, let state) = session else { return }
		let saved = KeymapStore(defaults).snapshot(for: draft.profile.initial, factory: factory)
		session = .editing(Draft(draft.profile, saved: saved), state)
	}

	func migrationPlan(factory: BindingArrays) -> Keymap.Merge? {
		guard let draft, let history else { return nil }
		return history.plan(for: draft.profile.arrays, factory: factory, explicit: draft.revision.edits)
	}

	func apply(_ plan: Keymap.Merge, decision: Keymap.Decision) {
		let selected = plan.selection(for: decision)
		editDraft { $0.select(selected.active, edits: selected.edits, usingPrevious: false) }
	}

	@objc func capture(_ device: InputDevice) {
		if case .editing(let draft, _) = session { session = .editing(draft, .listening(device)) }
	}

	@objc func endCapture() {
		if case .editing(let draft, _) = session { session = .editing(draft, .idle) }
	}

	@objc func cancel() { session = .idle }

	@objc var hasChanges: Bool { draft?.hasChanges == true }

	@discardableResult @objc func commit(to defaults: UserDefaults) -> Bool {
		guard let draft, KeymapStore(defaults).commit(draft) else { return false }
		cancel()
		return true
	}

	@objc func groups(_ device: InputDevice, layer: Int32) -> [[BindingFields]] {
		guard let profile, let layer = BindingLayer(rawValue: layer) else { return [] }
		return profile.groups(device, layer: layer).map { group in
			group.map { ["id": $0.id, "binding": $0.fields, "switchAction": $0.switchAction] }
		}
	}

	// Query after any mutation, including deletion of a shadowing chip.
	@objc func resolve(_ device: InputDevice, code: Int32, modifier: Int32, kind: InputTriggerKind,
					   mode: Int32, readFromLeft: Bool) -> BindingFields? {
		guard let profile, let mode = ViewerMode(rawValue: mode) else { return nil }
		let query = BindingLookup(domain: device == .mouse ? .mouse : .key, code: code, modifier: modifier)
		switch profile.resolve(query, kind: kind, mode: mode, readFromLeft: readFromLeft) {
		case .noMatch: return nil
		case .matchedNoOp(let entry): return ["id": entry.id, "executable": false]
		case .matchedExecutable(let entry, let action):
			return ["id": entry.id, "executable": true, "action": action]
		}
	}

	@discardableResult private func editDraft<T>(_ operation: (inout Draft) -> T) -> T? {
		guard case .editing(var draft, let state) = session else { return nil }
		let result = operation(&draft)
		session = .editing(draft, state)
		return result
	}

	private func update<T>(_ operation: (inout InputProfile) -> T) -> T? {
		editDraft { operation(&$0.profile) }
	}

	@objc func edit(_ id: UUID, changes: BindingFields) -> Bool {
		update { $0.edit(id, changes: changes) } ?? false
	}

	@objc func remove(_ id: UUID) -> Bool { update { $0.remove(id) } ?? false }

	@objc func append(_ fields: BindingFields, device: InputDevice, layer: Int32) -> UUID? {
		let domain: BindingDomain = device == .mouse ? .mouse : .key
		let spec = ActionSpec(domain: domain, fields: fields)
		guard let layer = BindingLayer(rawValue: layer), domain.device(fields) == device,
			  fields["action"] is NSNumber, spec.allowsNew(.decode(fields, domain: domain), layer: layer) else { return nil }
		return update { $0.append(fields, domain: domain, layer: layer) } ?? nil
	}

	@objc func overrideBase(_ id: UUID, layer: Int32, changes: BindingFields) -> UUID? {
		guard let layer = BindingLayer(rawValue: layer) else { return nil }
		return update { $0.overrideBase(id, in: layer, changes: changes) } ?? nil
	}

	@objc func reset(_ device: InputDevice, defaults: BindingArrays) {
		if device == .keyboard {
			editDraft { $0.select(Keymap(defaults), edits: [], usingPrevious: false) }
		} else {
			_ = update { $0.reset(device, defaults: defaults) }
		}
	}

	func restoreKeyboard() {
		guard let history else { return }
		let original = Keymap(history.original)
		editDraft { $0.select(original, edits: original.edits(from: history.legacy.keymap), usingPrevious: true) }
	}
}
