import AppKit

extension ShortcutKey {
	var label: String {
		let fields: NSDictionary = ["key": String(decoding: [code], as: UTF16.self), "modifier": modifiers]
		return fields.co_displayKeyName()
	}

	// Only presentation changes. The order of the persisted bindings decides precedence.
	var displayRank: Int {
		let column = InputKeyColumn(.keyboard(code, modifiers)).rawValue
		switch code {
		case 13, 65, 68, 83, 87, 97, 100, 115, 119: return column * 2
		default: return column * 2 + 1
		}
	}
}

struct ShortcutPair: Equatable {
	let index: Int
	let letter: ShortcutKey
	let arrow: ShortcutKey
	let match: ShortcutMatch

	func contains(_ key: ShortcutKey) -> Bool { key == letter || key == arrow }

	// Top, left, bottom, right. Ask the same keyboard layout used for the position keys.
	static func physicalKeys() -> [UInt16] {
		let keyboard = COPositionKeyboard()
		return [13, 0, 1, 2].map { keyboard.character(forCode: $0) }
	}

	static func pairs(physical: [UInt16], lookup: (ShortcutKey) -> ShortcutMatch?) -> [ShortcutPair] {
		let arrows: [UInt16] = [0xF700, 0xF702, 0xF701, 0xF703]
		return zip(physical, arrows).enumerated().compactMap { index, codes in
			let letter = ShortcutKey(codes.0), arrow = ShortcutKey(codes.1)
			guard codes.0 != 0, let match = lookup(arrow), lookup(letter) == match,
				  [0, 1, 8, 9, 30, 31, 32, 33].contains(match.action) else { return nil }
			return ShortcutPair(index: index, letter: letter, arrow: arrow, match: match)
		}
	}

	static func pairs(profile: InputProfile, mode: ViewerMode, physical: [UInt16] = physicalKeys()) -> [ShortcutPair] {
		pairs(physical: physical) { key in
			let lookup = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
			guard case .matchedExecutable(let entry, let action) = profile.resolve(lookup, kind: .keyboard, mode: mode) else { return nil }
			return ShortcutMatch(fields: entry.fields, action: action)
		}
	}
}

// A legend, not a second set of controls. Each key points back to the same
// editable pair in Settings or to the active command in the reader.
final class ShortcutCluster: NSView {
	private let pairs: [ShortcutPair]
	private let arrows: Bool
	var hover: ((Int?) -> Void)?
	var highlighted: Int? { didSet { if oldValue != highlighted { needsDisplay = true } } }
	private var area: NSTrackingArea?
	override var isFlipped: Bool { true }

	init(pairs: [ShortcutPair], arrows: Bool) {
		self.pairs = pairs
		self.arrows = arrows
		super.init(frame: .zero)
		identifier = .init(arrows ? "diagram.arrows" : "diagram.characters")
		setAccessibilityElement(true)
		setAccessibilityRole(.image)
		setAccessibilityLabel(pairs.map { $0.letter.label + " " + $0.arrow.label }.joined(separator: ", "))
	}

	required init?(coder: NSCoder) { fatalError() }

	private func rect(_ index: Int) -> NSRect {
		let w = floor((bounds.width - 4) / 3), h = floor((bounds.height - 2) / 2)
		let x = index == 0 ? 1 : index - 1
		return NSRect(x: CGFloat(x) * (w + 2), y: index == 0 ? 0 : h + 2, width: w, height: h)
	}

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let area { removeTrackingArea(area) }
		let next = NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self)
		addTrackingArea(next)
		area = next
	}

	override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
	override func mouseMoved(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		hover?(pairs.first { rect($0.index).contains(point) }?.index)
	}
	override func mouseExited(with event: NSEvent) { hover?(nil) }

	override func draw(_ dirtyRect: NSRect) {
		for pair in pairs {
			let active = pair.index == highlighted
			let frame = rect(pair.index)
			let text = (arrows ? pair.arrow.label : pair.letter.label) as NSString
			let path = NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4)
			(active ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.10)).setFill()
			path.fill()
			let style: [NSAttributedString.Key: Any] = [
				.font: NSFont.systemFont(ofSize: min(13, frame.height - 6), weight: .medium),
				.foregroundColor: active ? NSColor.selectedMenuItemTextColor : NSColor.labelColor
			]
			let size = text.size(withAttributes: style)
			text.draw(at: NSPoint(x: round(frame.midX - size.width / 2), y: round(frame.midY - size.height / 2)), withAttributes: style)
		}
	}
}

// Snapshot only the state that affects keyboard dispatch. Neither the guide
// nor Settings reads a file, opens a cover or mutates a menu to build this.
@objcMembers final class ShortcutContext: NSObject {
	var mode: Int32 = 0
	var readFromLeft = false
	var grid = false
	var original = false
	var shelf = false
	var images = false
	var opensSelection = false
	var enteringNumber = false
	var preview = false
	var gridActions = IndexSet()
	var unavailable = IndexSet()
	var aliases: [NSNumber: NSNumber] = [:]
	var titles: [NSNumber: String] = [:]
	var splitTitle: String?
	var undoTitle: String?
	var redoTitle: String?

	// A position follows the hardware key. Its current character is only
	// needed to display the legend and suppress conflicting bindings.
	struct Position: Equatable {
		let code: UInt16
		let key: ShortcutKey
	}
	private(set) var positions: [[Position?]] = []
	private(set) var reserved = Set<ShortcutKey>()
	func beginPositionRow() { positions.append([]) }

	@objc(addPositionCode:character:visible:)
	func addPosition(code: UInt16, character: UInt16, visible: Bool) {
		if positions.isEmpty { beginPositionRow() }
		let key = ShortcutKey(character)
		if character != 0 { reserved.insert(key) }
		positions[positions.count - 1].append(visible && character != 0 ? Position(code: code, key: key) : nil)
	}
}

struct ShortcutRow: Equatable {
	enum Cap: Equatable {
		case key(ShortcutKey)
		case digits(Set<ShortcutKey>)
		case position(ShortcutContext.Position)
		case numberEntry, deleteDigit
		case reference(String)

		var label: String {
			switch self {
			case .key(let key): return key.label
			case .digits, .numberEntry: return "0–9"
			case .position(let position): return position.key.label
			case .deleteDigit: return ShortcutKey(127).label
			case .reference(let label): return label
			}
		}

		func matches(_ key: ShortcutKey, hardwareCode: UInt16) -> Bool {
			switch self {
			case .key(let shortcut): return key == shortcut
			case .digits(let shortcuts): return shortcuts.contains(key)
			case .position(let position): return key.modifiers == 0 && position.code == hardwareCode
			case .numberEntry, .deleteDigit: return key.numberEntry == self
			case .reference: return false
			}
		}
	}

	let title: String
	let caps: [Cap]
	var keys: [String] { caps.map(\.label) }
	let command: ShortcutMatch?
	var action: Int32? { command?.action }
	var positionRows: [[ShortcutContext.Position?]] = []

	init(_ title: String, _ caps: [Cap], command: ShortcutMatch? = nil) {
		self.title = title
		self.caps = caps
		self.command = command
	}
}

private extension ShortcutKey {
	// The number field consumes digits and Backspace before dispatching
	// custom shortcuts. Fixed AppKit equivalents run before the field.
	var numberEntry: ShortcutRow.Cap? {
		if code == 127 { return .deleteDigit }
		guard let scalar = Unicode.Scalar(code), CharacterSet.decimalDigits.contains(scalar),
			  !claimedByMenu(undo: false, redo: false) else { return nil }
		return .numberEntry
	}
}

struct ShortcutSection: Equatable {
	let name: String
	let rows: [ShortcutRow]
}

// Only releases that change the default keys have a guide page. Migration
// and restore can still use the saved keyboard in any later release.
struct ShortcutChangeNotice {
	let title: String
	private let baseline: (version: String, defaults: Keymap.Legacy)

	init?(version: String?) {
		guard let version else { return nil }
		let parts = version.split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count == 2 || (parts.count == 3 && parts[2].first?.isNumber == true) else { return nil }
		let series = parts.prefix(2).joined(separator: ".")
		switch series {
		case "1.8": baseline = ("1.7.9", .hierarchy)
		default: return nil
		}
		title = String(format: inputString("Changes"), series)
	}

	func comparison(previous: BindingArrays?, standard: BindingArrays, catalog: InputCatalog) -> ShortcutChanges {
		ShortcutChanges(previous: previous ?? baseline.defaults.keymap.bindings, standard: standard, catalog: catalog,
						previousTitle: previous == nil ? baseline.version : inputString("PreviousLayout"))
	}
}

// Compare what will actually run, independently of the open book. Filtering
// applies to a whole row so an unchanged half of a pair stays visible.
struct ShortcutChanges {
	let previousTitle: String
	typealias Row = (title: String, previous: String, standard: String)
	let rows: [Row]

	init(previous: BindingArrays, standard: BindingArrays, catalog: InputCatalog, previousTitle: String = inputString("PreviousLayout"),
		 choices: Keymap.Edits? = nil, customizations: Keymap.Edits = []) {
		let source = Keymap(previous)
		self.previousTitle = previousTitle
		let target = Keymap(standard)
		let oldBase = source.actions(in: .base), newBase = target.actions(in: .base)

		func sorted(_ keys: [ShortcutKey]) -> [ShortcutKey] {
			keys.sorted { ($0.displayRank, $0.code, $0.modifiers) < ($1.displayRank, $1.code, $1.modifiers) }
		}
		func byAction(_ bindings: Keymap.Actions) -> [Int32: [ShortcutKey]] {
			Dictionary(grouping: bindings.keys, by: { bindings[$0]!.action }).mapValues(sorted)
		}
		func labels(_ actions: [Int32], in keys: [Int32: [ShortcutKey]]) -> String {
			let columns = actions.map { keys[$0, default: []].map(\.label) }
			if columns.count == 2, !columns[0].isEmpty, columns[0].count == columns[1].count {
				return zip(columns[0], columns[1]).map { $0 + " / " + $1 }.joined(separator: "\n")
			}
			return columns.map { $0.isEmpty ? "—" : $0.joined(separator: "  ") }.joined(separator: " / ")
		}

		let old = byAction(oldBase), new = byAction(newBase)
		var groups: [(String, [Int32])] = [
			(catalog.displayName(53), [53]), (catalog.displayName(54), [54]),
			(catalog.displayName(10), [10]), (inputString("ChangeMarks"), [6, 7]),
			(catalog.displayName(11), [11]), (inputString("ChangeSides"), [16, 15]),
			(catalog.displayName(InputReference.modeCycleAction), [InputReference.modeCycleAction])
		]
		let featured = Set(groups.flatMap(\.1))
		for action in InputSection.all.flatMap(\.keys) where !featured.contains(action) {
			let removed = !Set(old[action] ?? []).isSubset(of: new[action] ?? [])
			let added = Set(new[action] ?? []).subtracting(old[action] ?? [])
			let restored = added.contains { customizations.contains(Keymap.Slot(.base, $0)) }
			if removed || restored { groups.append((catalog.displayName(action), [action])) }
		}
		var result: [Row] = []
		for (title, actions) in groups {
			let changed = actions.flatMap { Set(old[$0] ?? []).symmetricDifference(new[$0] ?? []) }
			guard changed.contains(where: { choices?.contains(Keymap.Slot(.base, $0)) != true }) else { continue }
			var before = old, after = new
			if choices != nil, actions.count == 1, let action = actions.first {
				let a = Set(old[action] ?? []), b = Set(new[action] ?? [])
				if !a.isSubset(of: b) && !b.isSubset(of: a) {
					before[action]?.removeAll { b.contains($0) }
					after[action]?.removeAll { a.contains($0) }
				}
			}
			result.append((title, labels(actions, in: before), labels(actions, in: after)))
		}

		// A key with a changed amount, direction or local override needs its
		// own row. Group modes sharing the same effects, including mode 3.
		struct Detail: Hashable {
			let key: ShortcutKey
			let before: ShortcutMatch?
			let after: ShortcutMatch?
		}
		var details: [Detail] = [], scopes = [Detail: [ViewerMode]]()
		for layer in BindingLayer.allCases {
			let from = layer == .base ? oldBase : source.actions(in: layer)
			let to = layer == .base ? newBase : target.actions(in: layer)
			let modes = ViewerMode.allCases.filter { BindingLayer.resolve(for: .keyboard, viewerMode: $0) == layer }
			for key in sorted(Array(Set(from.keys).union(to.keys))) {
				let slot = Keymap.Slot(layer, key)
				guard from[key] != to[key], choices?.contains(slot) != true else { continue }
				if from[key] == oldBase[key] && to[key] == newBase[key] {
					// A change of action already appears above. A change of amount or
					// direction belongs to every mode inheriting the common binding.
					guard from[key]?.action == to[key]?.action else { continue }
				} else {
					// The diagram already explains new WASD defaults. The migration
					// summary only expands modes affected by a personal assignment.
					if choices != nil && !customizations.contains(slot) &&
						!customizations.contains(Keymap.Slot(.base, key)) { continue }
				}
				let detail = Detail(key: key, before: from[key], after: to[key])
				if scopes[detail] == nil { details.append(detail) }
				scopes[detail, default: []] += modes
			}
		}
		func actionName(_ match: ShortcutMatch?) -> String {
			guard let match else { return "—" }
			return catalog.displayName(match.action, value: match.value) + (match.reverses ? " ⇄" : "")
		}
		for detail in details {
			let modes = scopes[detail, default: []]
			let excluded = ViewerMode.allCases.filter { !modes.contains($0) }
			let scope: String
			if excluded.isEmpty { scope = inputString("AllModes") }
			else if excluded.count == 1, let mode = excluded.first {
				scope = String(format: inputString("ExceptMode"), InputCatalog.modeNames[Int(mode.rawValue)])
			} else {
				scope = modes.map { InputCatalog.modeNames[Int($0.rawValue)] }.joined(separator: " / ")
			}
			result.append((detail.key.label + "   " + scope, actionName(detail.before), actionName(detail.after)))
		}
		rows = result
	}
}

struct ShortcutMap: Equatable {
	let sections: [ShortcutSection]
	let pairs: [ShortcutPair]
	let legends: [String]
	let hasQuestionShortcut: Bool
	let mode: Int32
	let grid: Bool
	let original: Bool
	let shelf: Bool
	private let undo, redo: Bool

	// Keep the resolved command across redraws. The same event may mean
	// something else after switching surfaces, modes or bindings.
	enum Target {
		case pair(ShortcutPair)
		case command(ShortcutMatch?, ShortcutRow.Cap)
	}

	func target(for event: NSEvent) -> (key: ShortcutKey, target: Target)? {
		let surface: InputTriggerKind = original ? .fullImagePanel : grid ? .thumbnail : .keyboard
		guard let raw = ShortcutKey(event: event, surface: surface) else { return nil }
		let key = raw.menuEquivalent(undo: undo, redo: redo) ?? raw
		if let pair = pairs.first(where: { $0.contains(key) }) { return (key, .pair(pair)) }
		for section in sections {
			for row in section.rows {
				if let cap = row.caps.first(where: { $0.matches(key, hardwareCode: event.keyCode) }) {
					return (key, .command(row.command, cap))
				}
			}
		}
		return nil
	}

	static func bindings(_ arrays: BindingArrays, context: ShortcutContext) -> [BindingFields] {
		let base = arrays[BindingDomain.key.defaultsKey(.base)] ?? []
		if context.original {
			return ViewerActionResolver.originalImageBindings(base, actualSize: arrays[BindingDomain.key.defaultsKey(.mode3)] ?? [])
		}
		let layer = BindingLayer.resolve(for: context.grid ? .thumbnail : .keyboard,
			viewerMode: ViewerMode(rawValue: context.mode) ?? .fitScreen)
		return Keymap.ordered(arrays, layer: layer)
	}

	// The first match wins, including unknown or inactive commands. A disabled
	// override must not let a lower-priority binding appear in the reference.
	static func resolved(_ bindings: [BindingFields], context c: ShortcutContext) -> [(ShortcutKey, ShortcutMatch)] {
		var result: [(ShortcutKey, ShortcutMatch)] = []
		let context = Keymap.Context(readFromLeft: c.readFromLeft, surface: c.original ? .fullImagePanel : c.grid ? .thumbnail : .keyboard,
									 undo: c.undoTitle != nil, redo: c.redoTitle != nil)
		for entry in Keymap.effective(bindings, context: context) {
			let key = entry.key, match = entry.match
			if c.reserved.contains(key) { continue }
			if c.opensSelection && !c.enteringNumber && [3, 13].contains(key.code) && [0, 8].contains(key.modifiers) { continue }
			if c.grid {
				if !c.gridActions.contains(Int(match.action)) { continue }
			} else if c.original {
				if key.handledByOriginalPanel || ![0, 1, 30, 31, 32, 33, 46].contains(match.action) { continue }
			} else {
				if c.enteringNumber && key.numberEntry != nil { continue }
				if c.unavailable.contains(Int(match.action)) { continue }
			}
			let action = c.aliases[NSNumber(value: match.action)]?.int32Value ?? match.action
			result.append((key, action == match.action ? match : ShortcutMatch(action)))
		}
		if c.original {
			for (i, code) in [UInt16(0xF700), 0xF701, 0xF702, 0xF703].enumerated() {
				result.append((ShortcutKey(code), ShortcutMatch(30 + Int32(i), value: 20)))
			}
			result += [(ShortcutKey(32), ShortcutMatch(27)), (ShortcutKey(32, 1), ShortcutMatch(26)),
					   (ShortcutKey(0xF72C), ShortcutMatch(24)), (ShortcutKey(0xF72D), ShortcutMatch(25)),
					   (ShortcutKey(0xF729), ShortcutMatch(28)), (ShortcutKey(0xF72B), ShortcutMatch(29))]
		}
		if c.opensSelection && !c.enteringNumber && !c.unavailable.contains(57) && (!c.grid || c.gridActions.contains(57)) {
			result += [(ShortcutKey(13), ShortcutMatch(57)), (ShortcutKey(3, 8), ShortcutMatch(57))]
		}
		return result
	}

	static func canUseQuestionMark(_ bindings: [BindingFields], context: ShortcutContext, event: NSEvent? = nil) -> Bool {
		let flags = event.map { InputTrigger.keyboardMask($0.modifierFlags, code: 63) }
		if flags == nil || flags == 0 {
			if context.reserved.contains(ShortcutKey(63)) { return false }
		}
		return !(flags.map { [$0] } ?? [0, 1]).contains { modifier in
			ViewerActionResolver.resolveKeyAction(character: 63, modifier: modifier, bindings: bindings,
												  readFromLeft: context.readFromLeft) != nil
		}
	}

	init(arrays: BindingArrays, context c: ShortcutContext, catalog: InputCatalog, physical: [UInt16]) {
		let bindings = Self.bindings(arrays, context: c)
		let matches = Self.resolved(bindings, context: c)
		let byKey = Dictionary(uniqueKeysWithValues: matches)
		let pairs = ShortcutPair.pairs(physical: physical) { byKey[$0] }
		self.pairs = pairs
		undo = c.undoTitle != nil
		redo = c.redoTitle != nil
		grid = c.grid
		original = c.original
		shelf = c.shelf
		mode = c.mode
		hasQuestionShortcut = Self.canUseQuestionMark(bindings, context: c)
		func name(_ action: Int32, _ value: Double? = nil) -> String {
			if let title = c.titles[NSNumber(value: action)] { return title }
			if (c.shelf || c.images) && (action == 13 || action == 14), let value {
				let key = (c.shelf ? "Items" : "Images") + (action == 13 ? "Forward" : "Back")
				return String(format: inputString(key), String(Int(value)))
			}
			return catalog.displayName(action, value: value)
		}
		legends = pairs.map { name($0.match.action) }
		let byAction = Dictionary(grouping: matches, by: { $0.1.action })
		var output: [ShortcutSection] = []
		let regular = !c.grid && !c.original
		let layer = BindingLayer.resolve(for: .keyboard, viewerMode: ViewerMode(rawValue: c.mode) ?? .fitScreen)
		var sections = InputSection.sections(for: .key, layer: c.original ? .mode3 : c.grid ? .base : layer)
		// Keep context-specific commands above the fold. Preserve the same
		// action groups and ordering as the editor within each section.
		let order = ["Navigation", "Hierarchy", "DisplayMode", "Display", "Switchback", "Bookmarks"]
		sections.sort { (order.firstIndex(of: $0.name) ?? order.count) < (order.firstIndex(of: $1.name) ?? order.count) }
		for section in sections {
			var rows: [ShortcutRow] = []
			if section.name == "Hierarchy", c.positions.joined().contains(where: { $0 != nil }) {
				var row = ShortcutRow(inputString("Position"), c.positions.joined().compactMap { $0.map(ShortcutRow.Cap.position) })
				row.positionRows = c.positions
				rows.append(row)
			}
			for action in section.keys {
				let group = byAction[action] ?? []
				let byValue = Dictionary(grouping: group, by: { $0.1.value })
				if action == 39, group.count == 10, group.allSatisfy({ key, match in
					key.modifiers == 0 && (48...57).contains(key.code) && match.value == Double(Int(key.code) - 48) * 10
				}) {
					rows.append(ShortcutRow(inputString("PercentDigits"), [.digits(Set(group.map(\.0)))], command: ShortcutMatch(action)))
					continue
				}
				var fixed: ShortcutKey?
				if action == 46 && !regular {
					if c.grid { continue }
					fixed = .close
				} else if action == 18 && c.grid {
					fixed = .close
				} else if regular && !c.unavailable.contains(Int(action)) {
					fixed = ShortcutKey.menuKeys[action]
				}
				let values: [Double?] = byValue.isEmpty ? [nil] : byValue.keys.sorted { ($0 ?? 0) < ($1 ?? 0) }
				for value in values {
					var keys = (byValue[value] ?? []).map(\.0).filter { key in
						!pairs.contains { $0.contains(key) }
					}.sorted { $0.displayRank < $1.displayRank }
					if let fixed { keys.append(fixed) }
					if !keys.isEmpty {
						rows.append(ShortcutRow(name(action, value), keys.map(ShortcutRow.Cap.key),
												command: ShortcutMatch(action, value: value)))
					}
				}
				if action == InputReference.modeCycleAction && regular && !c.shelf {
					for (index, key) in ShortcutKey.modeKeys.enumerated() {
						let title = InputCatalog.modeNames[index]
						rows.append(ShortcutRow(index == 3 ? c.splitTitle ?? title : title, [.key(key)]))
					}
				}
			}
			if section.name == "Hierarchy" && c.preview {
				rows.append(ShortcutRow(InputReference.parent.title, [.reference(InputReference.parent.key)]))
			}
			if section.name == "Navigation" && c.grid {
				let bound = Set(bindings.compactMap(ShortcutKey.init(binding:)))
				let digits = (UInt16(48)...57).flatMap { [ShortcutKey($0), ShortcutKey($0, 8)] }
					.filter { $0.selectsGridNumber(hasBinding: bound.contains($0)) }
				rows.append(ShortcutRow(inputString("GridRange"), [.digits(Set(digits))]))
			}
			if section.name == "Navigation" && !c.original {
				if !bindings.contains(where: { ShortcutKey(binding: $0) == .filterByName }) {
					rows.append(ShortcutRow(inputString("GuideFilterByName"), [.key(.filterByName)]))
				}
				rows.append(ShortcutRow(inputString("GuideClearFilter"), [.key(.clearFilter)]))
			}
			if section.name == "Image" && regular && !bindings.contains(where: { ShortcutKey(binding: $0) == .imageAdjustments }) {
				rows.append(ShortcutRow(inputString("GuideFilters"), [.key(.imageAdjustments)]))
			}
			if section.name == "JumpTo" && c.enteringNumber {
				rows += [ShortcutRow(inputString("Digits"), [.numberEntry]), ShortcutRow(inputString("DeleteDigit"), [.deleteDigit])]
			}
			if section.name == "Bookmarks" {
				if let undo = c.undoTitle { rows.append(ShortcutRow(undo, [.key(.undo)])) }
				if let redo = c.redoTitle { rows.append(ShortcutRow(redo, [.key(.redo)])) }
			}
			if !rows.isEmpty { output.append(ShortcutSection(name: section.name, rows: rows)) }
		}
		self.sections = output
	}
}
