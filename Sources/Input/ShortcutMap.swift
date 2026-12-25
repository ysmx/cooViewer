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

struct ShortcutMatch: Equatable {
	let action: Int32
	let value: Double?
	let reverses: Bool

	init(_ action: Int32, value: Double? = nil, reverses: Bool = false) {
		self.action = action
		self.value = value
		self.reverses = reverses
	}

	init(fields: BindingFields, readFromLeft: Bool) {
		let spec = ActionSpec(domain: .key, fields: fields)
		self.init(spec.resolved(fields, readFromLeft: readFromLeft), value: spec.parameter?.effective(fields["value"]),
				  reverses: spec.supportsDirectionReverse && (fields["switchAction"] as? NSNumber)?.boolValue == true)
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

	static func pairs(profile: InputProfile, mode: ViewerMode) -> [ShortcutPair] {
		pairs(physical: physicalKeys()) { key in
			let lookup = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
			guard case .matchedExecutable(let entry, _) = profile.resolve(lookup, kind: .keyboard, mode: mode) else { return nil }
			return ShortcutMatch(fields: entry.fields, readFromLeft: false)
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
	var positions: [[String]] = []
	var reservedPositions: [String] = []
	var undoTitle: String?
	var redoTitle: String?
}

struct ShortcutRow: Equatable {
	let title: String
	let keys: [String]
	let action: Int32?
	var positionRows: [[String]] = []

	init(_ title: String, _ keys: [String], action: Int32? = nil) {
		self.title = title
		self.keys = keys
		self.action = action
	}
}

struct ShortcutSection: Equatable {
	let name: String
	let rows: [ShortcutRow]
}

// Compare the saved common shortcuts with the new defaults. The active
// window's zoom, reading direction and later edits must not change this page.
struct ShortcutChanges {
	let previousTitle: String
	let rows: [(title: String, previous: String, standard: String)]

	init(previous: BindingArrays?, standard: [BindingFields], catalog: InputCatalog) {
		let source = previous?[BindingDomain.key.defaultsKey(.base)]
		previousTitle = source == nil ? ShortcutMigration.reference.version : inputString("PreviousLayout")

		func byAction(_ bindings: [BindingFields]) -> [Int32: [ShortcutKey]] {
			let matches = ShortcutMap.resolved(bindings, context: ShortcutContext())
			return Dictionary(grouping: matches, by: { $0.1.action }).mapValues {
				$0.map(\.0).sorted { ($0.displayRank, $0.code, $0.modifiers) < ($1.displayRank, $1.code, $1.modifiers) }
			}
		}
		let old = byAction(source ?? ShortcutMigration.reference.bindings)
		let new = byAction(standard)
		func labels(_ actions: [Int32], in keys: [Int32: [ShortcutKey]]) -> String {
			let columns = actions.map { keys[$0, default: []].map(\.label) }
			// Keep each next/previous pair together, even in a narrow reader.
			if columns.count == 2, !columns[0].isEmpty, columns[0].count == columns[1].count {
				return zip(columns[0], columns[1]).map { $0 + " / " + $1 }.joined(separator: "\n")
			}
			return columns.map { $0.isEmpty ? "—" : $0.joined(separator: "  ") }.joined(separator: " / ")
		}

		var groups: [(String, [Int32])] = [
			(catalog.displayName(53), [53]), (catalog.displayName(54), [54]),
			(catalog.displayName(10), [10]), (inputString("ChangeMarks"), [6, 7]),
			(catalog.displayName(11), [11]), (inputString("ChangeSides"), [16, 15])
		]
		// Include any other keys the reader can no longer use for an old action.
		let featured = Set(groups.flatMap(\.1))
		for action in InputSection.all.flatMap(\.keys) where !featured.contains(action) {
			if let keys = old[action], !Set(keys).isSubset(of: new[action] ?? []) {
				groups.append((catalog.displayName(action), [action]))
			}
		}
		rows = groups.compactMap { title, actions in
			let before = labels(actions, in: old), after = labels(actions, in: new)
			return before == after ? nil : (title, before, after)
		}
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

	static func bindings(_ arrays: BindingArrays, context: ShortcutContext) -> [BindingFields] {
		let base = arrays[BindingDomain.key.defaultsKey(.base)] ?? []
		if context.original {
			return ViewerActionResolver.originalImageBindings(base, actualSize: arrays[BindingDomain.key.defaultsKey(.mode3)] ?? [])
		}
		let layer = BindingLayer.resolve(for: context.grid ? .thumbnail : .keyboard,
			viewerMode: ViewerMode(rawValue: context.mode) ?? .fitScreen)
		return layer == .base ? base : (arrays[BindingDomain.key.defaultsKey(layer)] ?? []) + base
	}

	// The first match wins, including unknown or inactive commands. A disabled
	// override must not let a lower-priority binding appear in the reference.
	static func resolved(_ bindings: [BindingFields], context c: ShortcutContext) -> [(ShortcutKey, ShortcutMatch)] {
		var seen = Set<ShortcutKey>()
		var result: [(ShortcutKey, ShortcutMatch)] = []
		let positions = Set(c.positions.joined().map { $0.uppercased() }).union(c.reservedPositions)
		for fields in bindings {
			guard let key = ShortcutKey(.decode(fields, domain: .key)), seen.insert(key).inserted else { continue }
			guard ActionSpec(domain: .key, fields: fields).executable else { continue }
			let match = ShortcutMatch(fields: fields, readFromLeft: c.readFromLeft)
			if key.code == 27 || key.code == 8 && !c.original { continue }
			if key.modifiers == 0 && positions.contains(key.label) { continue }
			if c.opensSelection && [3, 13].contains(key.code) && [0, 8].contains(key.modifiers) { continue }
			if c.grid {
				if key.selectsGridNumber || !c.gridActions.contains(Int(match.action)) { continue }
			} else if c.original {
				if key.handledByOriginalPanel || ![0, 1, 30, 31, 32, 33, 46].contains(match.action) { continue }
			} else {
				if c.enteringNumber && ((48...57).contains(key.code) || key.code == 127) { continue }
				if c.unavailable.contains(Int(match.action)) { continue }
			}
			if key.claimedByMenu(undo: c.undoTitle != nil, redo: c.redoTitle != nil) { continue }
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
			if context.positions.joined().contains("?") || context.reservedPositions.contains("?") { return false }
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
		let order = ["Navigation", "Hierarchy", "Display", "Switchback", "Bookmarks"]
		sections.sort { (order.firstIndex(of: $0.name) ?? order.count) < (order.firstIndex(of: $1.name) ?? order.count) }
		for section in sections {
			var rows: [ShortcutRow] = []
			if section.name == "Hierarchy", c.positions.joined().contains(where: { !$0.isEmpty }) {
				var row = ShortcutRow(inputString("Position"), c.positions.joined().filter { !$0.isEmpty })
				row.positionRows = c.positions
				rows.append(row)
			}
			for action in section.keys {
				let group = byAction[action] ?? []
				let byValue = Dictionary(grouping: group, by: { $0.1.value })
				if action == 39, group.count == 10, group.allSatisfy({ key, match in
					key.modifiers == 0 && (48...57).contains(key.code) && match.value == Double(Int(key.code) - 48) * 10
				}) {
					rows.append(ShortcutRow(inputString("PercentDigits"), ["0–9"], action: action))
					continue
				}
				var fixed: [String] = []
				if action == 46 && !regular {
					if c.grid { continue }
					fixed = ["⌘W"]
				} else if action == 18 && c.grid {
					fixed = ["⌘W"]
				} else if regular && !c.unavailable.contains(Int(action)) {
					fixed = InputReference.fixedShortcuts(for: action, device: .keyboard)
				}
				let values: [Double?] = byValue.isEmpty ? [nil] : byValue.keys.sorted { ($0 ?? 0) < ($1 ?? 0) }
				for value in values {
					var keys = (byValue[value] ?? []).map(\.0).filter { key in
						!pairs.contains { $0.contains(key) }
					}.sorted { $0.displayRank < $1.displayRank }.map(\.label)
					keys += fixed.filter { !keys.contains($0) }
					if !keys.isEmpty { rows.append(ShortcutRow(name(action, value), keys, action: action)) }
				}
				if action == 42 && regular && !c.shelf {
					for (index, ref) in InputReference.modes.enumerated() {
						rows.append(ShortcutRow(index == 3 ? c.splitTitle ?? ref.title : ref.title, [ref.key]))
					}
				}
			}
			if section.name == "Hierarchy" && c.preview {
				rows.append(ShortcutRow(InputReference.parent.title, [InputReference.parent.key]))
			}
			if section.name == "Navigation" && c.grid { rows.append(ShortcutRow(inputString("GridRange"), ["0–9"])) }
			if section.name == "Image" && regular { rows.append(ShortcutRow(inputString("GuideFilters"), ["⇧⌘F"])) }
			if section.name == "JumpTo" && c.enteringNumber {
				rows += [ShortcutRow(inputString("Digits"), ["0–9"]), ShortcutRow(inputString("DeleteDigit"), ["⌫"])]
			}
			if section.name == "Bookmarks" {
				if let undo = c.undoTitle { rows.append(ShortcutRow(undo, ["⌘Z"])) }
				if let redo = c.redoTitle { rows.append(ShortcutRow(redo, ["⇧⌘Z"])) }
			}
			if !rows.isEmpty { output.append(ShortcutSection(name: section.name, rows: rows)) }
		}
		self.sections = output
	}
}
