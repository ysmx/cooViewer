import Foundation

struct ActionParameter {
	enum Kind { case integer, decimal }
	let kind: Kind
	let unit: String
	let range: ClosedRange<Double>
	let initial: Double
	let missing: Double = 0

	func effective(_ value: Any?) -> Double {
		guard let number = value as? NSNumber ?? (value as? NSString).map({ NSNumber(value: $0.doubleValue) }) else { return missing }
		return kind == .integer ? Double(number.int32Value) : Double(number.floatValue)
	}
}

struct ActionSpec {
	enum Action: Hashable { case known(Int32), raw(Int32) }
	let domain: BindingDomain
	let code: Int32
	let action: Action

	init(domain: BindingDomain, fields: BindingFields) {
		self.domain = domain
		code = (fields["action"] as? NSNumber)?.int32Value ?? 0
		action = (0...(domain == .key ? 58 : 70)).contains(code) ? .known(code) : .raw(code)
	}

	var executable: Bool {
		if case .raw = action { return false }
		return domain != .mouse || code != 41
	}

	private var mirror: Int32? { ViewerActionResolver.mirror(code, domain: domain) }
	var supportsDirectionReverse: Bool { mirror != nil }

	func resolved(_ fields: BindingFields, readFromLeft: Bool) -> Int32 {
		if readFromLeft, (fields["switchAction"] as? NSNumber)?.boolValue == true { return mirror ?? code }
		return code
	}

	var allowedNewLayers: Set<BindingLayer> {
		if case .raw = action { return [] }
		return domain == .mouse && code == 41 ? [.mode2, .mode3] : Set(BindingLayer.allCases)
	}

	var allowedNewTriggers: Set<InputTriggerKind> {
		if case .raw = action { return [] }
		if domain == .key { return [.keyboard, .remote] }
		return code == 41 ? [.dragScroll] : [.click, .drag, .directionalDrag, .multiTouch]
	}

	func allowsNew(_ trigger: InputTrigger, layer: BindingLayer) -> Bool {
		guard allowedNewLayers.contains(layer) else { return false }
		let kind: InputTriggerKind
		switch trigger {
		case .keyboard: kind = .keyboard
		case .remote: kind = .remote
		case .click: kind = .click
		case .multiTouch: kind = .multiTouch
		case .drag(_, nil, let modifiers):
			if code != 41 && modifiers != 0 { return false }
			kind = code == 41 ? .dragScroll : .drag
		case .drag: kind = .directionalDrag
		case .raw: return false
		}
		return allowedNewTriggers.contains(kind)
	}

	var parameter: ActionParameter? {
		switch (domain, code) {
		case (.key, 13...14), (.mouse, 5), (.mouse, 19...20):
			return ActionParameter(kind: .integer, unit: "ページ", range: 1...Double(Int32.max), initial: 10)
		case (.key, 39):
			return ActionParameter(kind: .integer, unit: "%", range: 0...100, initial: 10)
		case (.key, 30...33), (.mouse, 37...40):
			return ActionParameter(kind: .integer, unit: "pt", range: 1...Double(Int32.max), initial: 20)
		case (.key, 37...38), (.mouse, 47...48):
			return ActionParameter(kind: .decimal, unit: "倍", range: 0.01...Double(Float.greatestFiniteMagnitude), initial: 1)
		default: return nil
		}
	}

	private static let sides: [Int32: (String, String)] = [
		0: ("次のページ", "前のページ"), 1: ("1ページ進む", "1ページ戻る"),
		2: ("最終ページ", "先頭ページ"), 3: ("次のしおり", "前のしおり"),
		4: ("次のフォルダ", "前のフォルダ"), 5: ("指定ページ数進む", "指定ページ数戻る"),
		27: ("左側の原寸表示", "右側の原寸表示"),
		42: ("下へスクロール／次のページ", "上へスクロール／前のページ"),
		46: ("次のサブフォルダ", "前のサブフォルダ"), 55: ("左回転", "右回転")
	]
	var supportsSideSplit: Bool { domain == .mouse && Self.sides[code] != nil }

	func preview(readFromLeft: Bool) -> String? {
		guard supportsSideSplit, let (forward, back) = Self.sides[code] else { return nil }
		let direction = readFromLeft ? "左から右" : "右から左"
		return "通常閲覧時・\(direction)のとき：画面左半分クリック＝\(readFromLeft ? back : forward) / 画面右半分クリック＝\(readFromLeft ? forward : back)"
	}
}
