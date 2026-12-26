//
//  NSDictionary_Adding.swift
//  cooViewer
//
//  Display-order comparators use the same sections as the input editor.
//  Sorting a copy for display never changes the priority of saved bindings.
//

import Foundation

extension NSDictionary {

	private static let keyArrayOrder = InputSection.all.flatMap { $0.keys.map(Int.init) }
	private static let mouseArrayOrder = InputSection.all.flatMap { $0.mouse.map(Int.init) }

	private func co_actionNumber() -> Int {
		(self["action"] as? NSNumber)?.intValue ?? 0
	}

	// The original Objective-C fell back to comparing two autoreleased
	// NSString instances with `<`/`==`/`>` (pointer comparison, not value
	// comparison) when an action wasn't found in the canonical order array -
	// effectively meaningless, and never actually exercised since the arrays
	// above already enumerate every valid action number. This numeric
	// fallback preserves the same "never actually reached" status without
	// replicating the pointer-comparison quirk.
	private static func co_compare(_ action: Int, _ otherAction: Int, order: [Int], tieBreaker: () -> ComparisonResult) -> ComparisonResult {
		if let index = order.firstIndex(of: action), let otherIndex = order.firstIndex(of: otherAction) {
			if index < otherIndex { return .orderedAscending }
			if index > otherIndex { return .orderedDescending }
			return tieBreaker()
		}
		if action < otherAction { return .orderedAscending }
		if action > otherAction { return .orderedDescending }
		return .orderedSame
	}

	private func co_keySortRank() -> Int {
		let modifier = (self["modifier"] as? NSNumber)?.uint32Value ?? 0
		if modifier == 100 { return 4 } // Apple Remote
		guard let key = self["key"] as? String, key.utf16.count == 1, let code = key.utf16.first else {
			return 2
		}
		let action = co_actionNumber()
		switch (action, code, modifier) {
		case (0...1, 0x20, _),
			 (2...3, 0xF702...0xF703, 1),
			 (4...5, 0xF702...0xF703, _),
			 (21, 0x0D, _),
			 (8, 0xF701, 0), (9, 0xF700, 0),
			 (35, 0xF701, 1), (36, 0xF700, 1),
			 (55, 0xF700, 2), (56, 0xF701, 2),
			 (57, 0xF701, 16), (58, 0xF700, 16):
			return 0 // Menu primary shortcut
		default:
			break
		}
		if (modifier & 8) != 0 { return 3 } // Numeric keypad
		switch code {
		case 0xF700...0xF703, 0x20, 0x0D, 0x09, 0x19, 0x7F, 0x08:
			return 1 // Arrows & standard navigation keys
		default:
			return 2 // Letter / symbol alternatives (e.g. Z, X)
		}
	}

	@objc(co_displayKeyName)
	func co_displayKeyName() -> String {
		let modifier = (self["modifier"] as? NSNumber)?.uint32Value ?? 0
		if modifier == 100 {
			return (self["keyname"] as? String) ?? ""
		}
		guard let key = self["key"] as? String, key.utf16.count == 1, let code = key.utf16.first else {
			return (self["keyname"] as? String) ?? ""
		}
		var prefix = ""
		if (modifier & 4) != 0 { prefix += "⌃" }
		if (modifier & 2) != 0 { prefix += "⌥" }
		if (modifier & 1) != 0 { prefix += "⇧" }
		if (modifier & 16) != 0 { prefix += "⌘" }
		if (modifier & 8) != 0 && code != 0x03 { prefix += "Num " }

		let label: String
		switch code {
		case 0x20: label = "Space"
		case 0x0D: label = "↩"
		case 0x03: label = "⌅"
		case 0x09, 0x19: label = "⇥"
		case 0x7F, 0x08: label = "⌫"
		case 0xF728: label = "⌦"
		case 0xF700: label = "↑"
		case 0xF701: label = "↓"
		case 0xF702: label = "←"
		case 0xF703: label = "→"
		case 0xF72C: label = "⇞"
		case 0xF72D: label = "⇟"
		case 0xF729: label = "↖"
		case 0xF72B: label = "↘"
		case 0xF739: label = "⌧"
		case 0xF704...0xF713: label = "F\(Int(code - 0xF704) + 1)"
		default: label = key.uppercased()
		}
		return prefix + label
	}

	@objc(keyArrayCompare:)
	func co_keyArrayCompare(_ otherDic: NSDictionary) -> ComparisonResult {
		NSDictionary.co_compare(co_actionNumber(), otherDic.co_actionNumber(), order: NSDictionary.keyArrayOrder) {
			let selfRank = co_keySortRank()
			let otherRank = otherDic.co_keySortRank()
			if selfRank < otherRank { return .orderedAscending }
			if selfRank > otherRank { return .orderedDescending }
			let selfKey = self["key"] as? String ?? ""
			let otherKey = otherDic["key"] as? String ?? ""
			let keyResult = selfKey.compare(otherKey, options: .caseInsensitive)
			if keyResult != .orderedSame { return keyResult }
			let selfModifier = (self["modifier"] as? NSNumber) ?? 0
			let otherModifier = (otherDic["modifier"] as? NSNumber) ?? 0
			return selfModifier.compare(otherModifier)
		}
	}

	@objc(mouseArrayCompare:)
	func co_mouseArrayCompare(_ otherDic: NSDictionary) -> ComparisonResult {
		NSDictionary.co_compare(co_actionNumber(), otherDic.co_actionNumber(), order: NSDictionary.mouseArrayOrder) {
			let selfModifier = (self["modifier"] as? NSNumber) ?? 0
			let otherModifier = (otherDic["modifier"] as? NSNumber) ?? 0
			return selfModifier.compare(otherModifier)
		}
	}
}
