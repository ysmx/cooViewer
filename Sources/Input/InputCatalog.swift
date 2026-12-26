import AppKit

func inputString(_ key: String) -> String {
	NSLocalizedString("Input." + key, comment: "")
}

// The same order drives the list and the action picker. The stored arrays
// have a different responsibility: the first matching binding wins.
struct InputSection {
	let name: String
	let keys: [Int32]
	let mouse: [Int32]

	func codes(_ domain: BindingDomain) -> [Int32] { domain == .key ? keys : mouse }

	static let all: [InputSection] = [
		.init(name: "Navigation", keys: [0, 1, 9, 8],
			  mouse: [6, 7, 0, 8, 9, 1, 19, 20, 5, 11, 10, 2]),
		.init(name: "Folders", keys: [],
			  mouse: [14, 15, 4, 67, 68, 44, 45, 46, 69, 70]),
		.init(name: "Hierarchy", keys: [58, 57], mouse: []),
		.init(name: "PageSteps", keys: [2, 3, 13, 14], mouse: []),
		.init(name: "Ends", keys: [5, 4, 55, 56], mouse: []),
		.init(name: "Continuous", keys: [35, 36], mouse: []),
		.init(name: "Scrolling", keys: [30, 31, 32, 33, 24, 25, 27, 26, 28, 29],
			  mouse: [41, 37, 38, 39, 40, 31, 32, 34, 33, 42, 35, 36]),
		.init(name: "JumpTo", keys: [21, 39], mouse: []),
		.init(name: "Bookmarks", keys: [10, 6, 7], mouse: [16, 12, 13, 3]),
		.init(name: "Switchback", keys: [53, 54], mouse: [65, 66]),
		.init(name: "DisplayMode", keys: [InputReference.modeCycleAction, 51, 52], mouse: [51, 63, 64]),
		.init(name: "Display", keys: [18, 12, 20, 49], mouse: [24, 18, 26, 61]),
		.init(name: "Image", keys: [41, 40, 16, 15, 34, 37, 38], mouse: [50, 49, 55, 22, 21, 27, 43, 47, 48]),
		.init(name: "Reading", keys: [19, 11, 45, 47, 17], mouse: [25, 17, 56, 58, 23]),
		.init(name: "Files", keys: [48, 23, 22, 44, 43, 50, 46], mouse: [60, 29, 28, 30, 53, 52, 54, 62, 57, 59])
	]

	static func sections(for domain: BindingDomain, layer: BindingLayer) -> [InputSection] {
		let axes: [Int32] = layer == .mode2 ? [30, 31] : [32, 33, 30, 31]
		return all.compactMap { section in
			guard !section.codes(domain).isEmpty else { return nil }
			guard domain == .key, layer != .base else { return section }
			var keys = section.keys
			if section.name == "Navigation" { keys.insert(contentsOf: axes, at: layer == .mode2 ? 2 : 0) }
			if section.name == "Scrolling" { keys.removeAll(where: axes.contains) }
			return InputSection(name: section.name, keys: keys, mouse: section.mouse)
		}
	}
}

extension InputProfile {
	func displayedEntries(_ device: InputDevice, layer: BindingLayer) -> [BindingEntry] {
		let domain: BindingDomain = device == .mouse ? .mouse : .key
		let local = entries(domain, layer).filter { $0.device == device }
		guard layer != .base else { return local }
		return local + entries(domain, .base).filter {
			$0.device == device && $0.spec.executable && $0.spec.allowsNew($0.trigger, layer: layer)
				&& $0.winner(in: self, at: layer)?.id == $0.id
		}
	}
}

struct InputCatalog {
	let domain: BindingDomain
	let names: [Int32: String]
	private static let modeStrings = [
		(name: "Fit to Screen", label: "Base"),
		(name: "Fit to Screen Width", label: "Width"),
		(name: "No Scale", label: "Actual"),
		(name: "Fit to Screen Width(divide)", label: "Divided")
	]
	static let modeNames = modeStrings.map { NSLocalizedString($0.name, comment: "") }
	static let modeLabels = modeStrings.map { inputString($0.label) }
	static let remoteCodes: [Int32] = [2, 4, 64, 32, 8, 16]
	static let remoteNames = ["Volume up", "Volume down", "Left", "Right", "Menu", "Play"]

	@MainActor init(menu: NSMenu, domain: BindingDomain) {
		self.domain = domain
		var names: [Int32: String] = [:]
		for item in menu.items.dropFirst().flatMap({ $0.submenu?.items ?? [$0] }) where !item.isSeparatorItem && item.tag >= 0 {
			names[Int32(item.tag)] = item.title
		}
		self.names = names
	}

	func displayName(_ code: Int32, value: Double? = nil) -> String {
		let name = names[code] ?? "#\(code)"
		guard let value, let p = ActionSpec(domain: domain, fields: ["action": code]).parameter else { return name }
		let amount = p.string(value)
		if domain == .key {
			switch code {
			case 13: return String(format: inputString("ForwardBy"), amount)
			case 14: return String(format: inputString("BackBy"), amount)
			case 39: return String(format: inputString("AtPercent"), amount)
			default: break
			}
		}
		return name + " " + amount + p.localizedUnit
	}

	func title(_ entry: BindingEntry) -> String { displayName(entry.spec.code, value: entry.group.value) }

	@MainActor func populate(_ picker: NSPopUpButton, layer: BindingLayer) {
		picker.autoenablesItems = false
		picker.addItem(withTitle: inputString("Action"))
		picker.lastItem?.tag = -1
		for section in InputSection.sections(for: domain, layer: layer) {
			let codes = section.codes(domain).filter {
				names[$0] != nil && ActionSpec(domain: domain, fields: ["action": $0]).allowedNewLayers.contains(layer)
			}
			guard !codes.isEmpty else { continue }
			let separator = NSMenuItem.separator()
			separator.tag = -2
			picker.menu?.addItem(separator)
			for code in codes {
				let item = NSMenuItem(title: displayName(code), action: nil, keyEquivalent: "")
				item.tag = Int(code)
				picker.menu?.addItem(item)
			}
		}
	}

	static func remoteFields(_ index: Int) -> BindingFields {
		["key": String(UnicodeScalar(Int(remoteCodes[index]))!), "modifier": 100, "keyname": "AppleRemote " + remoteNames[index]]
	}

	static func triggerName(_ entry: BindingEntry) -> String {
		switch entry.trigger {
		case .keyboard: return (entry.fields as NSDictionary).co_displayKeyName()
		case .remote(let code):
			return remoteCodes.firstIndex(of: Int32(code)).map { inputString(remoteNames[$0]) } ?? "#\(code)"
		case .raw: return inputString("Unknown") + " #\(entry.lookup.code)"
		default:
			let b = entry.lookup.code
			let m = entry.lookup.modifier
			if b == 0 && entry.lookup.fixedClick != nil { return inputString("ControlClick") }
			let mask = m % 100
			let prefix = (mask & 4 != 0 ? "⌃" : "") + (mask & 2 != 0 ? "⌥" : "") + (mask & 1 != 0 ? "⇧" : "")
			if b == 1 && m < 100 { return prefix + (mask & 16 != 0 ? "⌘" : "") + inputString("SecondaryClick") }
			if b >= 1000 { return prefix + inputString("Gesture\(b / 1000)") }
			let name = b < 3 ? inputString("Button\(b)") : inputString("Button") + " \(b)"
			return prefix + name + " " + inputString("Motion\(m / 100)")
		}
	}
}

extension ActionParameter {
	var localizedUnit: String { unit == "ページ" ? inputString("Pages") : unit == "倍" ? inputString("Times") : unit }
	func string(_ n: Double) -> String { kind == .integer ? String(Int32(n)) : String(Float(n)) }
}

struct InputReference {
	let title: String
	let key: String
	let column: InputKeyColumn
	let aliases: [String]

	init(_ title: String, _ key: String, _ column: InputKeyColumn = .characters, aliases: [String] = []) {
		self.title = title
		self.key = key
		self.column = column
		self.aliases = aliases
	}

	static let modeCycleAction: Int32 = 42
	static let modes = zip(InputCatalog.modeNames, ShortcutKey.modeKeys).map { InputReference($0.0, $0.1.label) }
	static let parent = InputReference(inputString("ParentPreview"), inputString("HoldCommand"), .other,
									   aliases: [inputString("HoldAlias"), "command"])

	static func fixedShortcuts(for action: Int32, device: InputDevice) -> [String] {
		switch device {
		case .keyboard: return ShortcutKey.menuKeys[action].map { [$0.label] } ?? []
		case .mouse: return BindingLookup.contextMenuClicks.filter { $0.spec.code == action }.map(InputCatalog.triggerName)
		case .remote: return []
		}
	}
}

struct InputSearch {
	private let term: String
	private let isLetterKey: Bool

	init(_ text: String, device: InputDevice = .keyboard) {
		let folded = Self.fold(text)
		isLetterKey = device == .keyboard && folded.utf8.count == 1 && folded.first?.isLetter == true
		term = folded == "+" ? folded : folded.replacingOccurrences(of: "+", with: "")
			.replacingOccurrences(of: "cmd", with: "command")
			.replacingOccurrences(of: "ctrl", with: "control")
	}

	private static func fold(_ s: String) -> String {
		s.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
			.filter { !$0.isWhitespace }
	}

	var isEmpty: Bool { term.isEmpty }

	func matches(_ text: String) -> Bool {
		!isLetterKey && (isEmpty || Self.fold(text).contains(term))
	}

	func matchesKey(_ key: String) -> Bool {
		// A single letter names the key, even with modifiers. It must not
		// match a substring of a label, such as the B in Tab or Bookmarks.
		if isLetterKey {
			let baseKey = key.drop(while: { "⌃⌥⇧⌘".contains($0) })
			return Self.fold(String(baseKey)) == term
		}
		if matches(key) { return true }
		let aliases: [(String, String, String)] = [
			("⌘", "command", "コマンド"), ("⌃", "control", "コントロール"), ("⌥", "option", "オプション"),
			("⇧", "shift", "シフト"), ("⇥", "tab", "タブ"), ("⌫", "delete", "削除"), ("↩", "return", "リターン"),
			("⌅", "enter", "エンター"), ("Space", "space", "スペース"), ("←", "left", "左"), ("→", "right", "右"),
			("↓", "down", "下"), ("↑", "up", "上"), ("⇞", "pageup", "ページアップ"), ("⇟", "pagedown", "ページダウン"),
			("↖", "home", "ホーム"), ("↘", "end", "エンド")
		]
		var en = key, ja = key
		for (sign, english, japanese) in aliases where key.contains(sign) {
			en = en.replacingOccurrences(of: sign, with: english)
			ja = ja.replacingOccurrences(of: sign, with: japanese)
		}
		return matches(en) || matches(ja)
	}
}
