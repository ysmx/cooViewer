import XCTest
import AppKit

final class InputBindingModelTests: XCTestCase {
	private func key(_ text: String, _ mod: Int, _ action: Int) -> BindingFields {
		["key": text, "modifier": mod, "action": action]
	}

	private func mouse(_ mod: Int, _ action: Int, button: Int = 0) -> BindingFields {
		["button": button, "modifier": mod, "action": action]
	}

	private let menu = BindingLookup(domain: .key, code: 8, modifier: 100)
	private let drag = BindingLookup(domain: .mouse, code: 0, modifier: 202)

	func testApplicationMenuKeysCannotBeAddedOrReassignedAndLegacyValuesCanBeRepaired() throws {
		let saved = ["KeyArray": [key("o", 16, 4), key("z", 16, 1), key("i", 16, 5)]]
		var profile = InputProfile(saved)
		let entries = profile.entries(.key, .base)
		let legacy = try XCTUnwrap(entries.first)
		let custom = try XCTUnwrap(entries.last)
		XCTAssertNil(profile.resolve(legacy.lookup, kind: .keyboard, mode: .fitScreen).entry)
		XCTAssertEqual(profile.resolve(entries[1].lookup, kind: .keyboard, mode: .fitScreen).entry?.spec.code, 1)
		for binding in [key("o", 16, 5), key("O", 17, 5), key("h", 18, 5), key("F", 17, 5),
						key("w", 16, 5), key("1", 16, 5), key("z", 16, 5), key("Z", 17, 5)] {
			XCTAssertNil(profile.append(binding, domain: .key, layer: .base))
			XCTAssertFalse(profile.edit(custom.id, changes: binding))
			XCTAssertNil(profile.overrideBase(custom.id, in: .mode3, changes: binding))
		}
		XCTAssertFalse(profile.edit(legacy.id, changes: ["action": 5]))
		XCTAssertFalse(profile.hasChanges)
		XCTAssertEqual(profile.arrays as NSDictionary, saved as NSDictionary)
		XCTAssertTrue(profile.edit(legacy.id, changes: ["key": "u"]))
		XCTAssertTrue(profile.remove(entries[1].id))
	}

	func testFixedContextClicksWinInAllModesWithoutRewritingSavedBindings() throws {
		let old = [mouse(0, 6, button: 1), mouse(4, 7), mouse(0, 59, button: 1)]
		let arrays = ["MouseArray": old, "MouseArrayMode2": old, "MouseArrayMode3": old]
		let editor = InputBindingEditor()
		editor.begin(arrays)
		for mode: Int32 in 0...3 {
			for (button, mask): (Int32, Int32) in [(1, 0), (0, 4)] {
				let result = editor.resolve(.mouse, code: button, modifier: mask, kind: .click, mode: mode, readFromLeft: true)
				XCTAssertEqual(result?["action"] as? Int32, 59)
				let id = try XCTUnwrap(result?["id"] as? UUID)
				XCTAssertFalse(editor.remove(id))
				XCTAssertFalse(editor.edit(id, changes: ["action": 7]))
				XCTAssertNil(editor.overrideBase(id, layer: 1, changes: ["action": 7]))
			}
		}
		XCTAssertFalse(editor.hasChanges)
		XCTAssertEqual(editor.profile?.arrays as NSDictionary?, arrays as NSDictionary)
	}

	func testFixedClicksKeepTheirIdentityAcrossConcurrentLookupsAndLocalEdits() {
		let ids = BindingLookup.contextMenuClicks.map(\.id)
		XCTAssertEqual(Set(ids).count, 2)
		DispatchQueue.concurrentPerform(iterations: 32) { iteration in
			let index = iteration % 2
			var entry = BindingLookup.contextMenuClicks[index]
			let lookup = entry.lookup
			entry.fields["action"] = 7
			XCTAssertEqual(lookup.fixedClick?.id, ids[index])
			XCTAssertEqual(lookup.fixedClick?.spec.code, 59)
		}
	}

	func testCannotRecordOrReplaceFixedClicksButCanAddOtherContextMenuTriggers() throws {
		let editor = InputBindingEditor()
		editor.begin(["MouseArray": [mouse(0, 43, button: 2)]])
		let id = try XCTUnwrap(editor.profile?.entries(.mouse, .base).first?.id)
		for fixed in [mouse(0, 59, button: 1), mouse(4, 6)] {
			for layer: Int32 in 0...2 {
				XCTAssertNil(editor.append(fixed, device: .mouse, layer: layer))
				XCTAssertNil(editor.overrideBase(id, layer: layer, changes: fixed))
			}
			XCTAssertFalse(editor.edit(id, changes: fixed))
		}
		XCTAssertFalse(editor.hasChanges)
		for extra in [mouse(2, 59, button: 1), mouse(200, 59, button: 1), mouse(104, 41),
					  mouse(0, 59, button: 3), mouse(0, 59, button: 1000)] {
			XCTAssertNotNil(editor.append(extra, device: .mouse, layer: 1))
		}
		XCTAssertTrue(editor.edit(id, changes: ["action": 59]))
		XCTAssertTrue(editor.remove(id))
	}

	func testCommandRightClickCanBeAssignedWithoutReplacingItsDefault() throws {
		let editor = InputBindingEditor()
		editor.begin(["MouseArray": [mouse(2, 7, button: 1)]])
		func action(_ mask: Int32, mode: Int32 = 1) -> Int32? {
			editor.resolve(.mouse, code: 1, modifier: mask, kind: .click, mode: mode, readFromLeft: false)?["action"] as? Int32
		}
		XCTAssertEqual(action(16), 59)
		XCTAssertEqual(action(18), 7)
		let id = try XCTUnwrap(editor.append(mouse(16, 6, button: 1), device: .mouse, layer: 1))
		let entry = try XCTUnwrap(editor.profile?.entries(.mouse, .mode2).first)
		XCTAssertEqual(entry.trigger, .click(1, 16))
		XCTAssertEqual(InputCatalog.triggerName(entry), "⌘" + inputString("SecondaryClick"))
		XCTAssertEqual(action(16), 6)
		XCTAssertEqual(action(16, mode: 3), 6)
		XCTAssertEqual(action(16, mode: 0), 59)
		XCTAssertEqual(action(0), 59)
		XCTAssertTrue(editor.remove(id))
		XCTAssertEqual(action(16), 59)
	}

	func testRightDragDirectionDoesNotAddAControlModifierToItsLabel() {
		for direction in 1...5 {
			for mask in [0, 4] {
				let fields = mouse(direction * 100 + mask, 59, button: 1)
				let drag = BindingEntry(domain: .mouse, layer: .base, index: 0, fields: fields)
				XCTAssertEqual(InputCatalog.triggerName(drag).hasPrefix("⌃"), mask == 4)
			}
		}
	}

	func testDividedWidthRoutes() {
		for kind: InputTriggerKind in [.keyboard, .remote, .directionalDrag, .dragScroll, .multiTouch] {
			XCTAssertEqual(BindingLayer.resolve(for: kind, viewerMode: .dividedWidth), .mode3)
		}
		XCTAssertEqual(BindingLayer.resolve(for: .click, viewerMode: .dividedWidth), .mode2)
		for kind: InputTriggerKind in [.thumbnail, .fullImagePanel] {
			XCTAssertEqual(BindingLayer.resolve(for: kind, viewerMode: .dividedWidth), .base)
		}
		let profile = InputProfile(["MouseArrayMode2": [mouse(0, 1)], "MouseArrayMode3": [mouse(0, 2), mouse(0, 3, button: 1000)]])
		XCTAssertEqual(profile.resolve(.init(domain: .mouse, code: 0, modifier: 0), kind: .click, mode: .dividedWidth).entry?.spec.code, 1)
		XCTAssertEqual(profile.resolve(.init(domain: .mouse, code: 1000, modifier: 0), kind: .multiTouch, mode: .dividedWidth).entry?.spec.code, 3)
	}

	func testRemoteMenuKeepsItsOwnDeviceAndLayers() {
		let profile = InputProfile(["KeyArray": [key("\u{7F}", 100, 9), key("\u{8}", 100, 0)],
									"KeyArrayMode2": [key("\u{8}", 100, 1)], "KeyArrayMode3": [key("\u{8}", 100, 4)]])
		for (mode, action): (ViewerMode, Int32) in [(.fitScreen, 0), (.fitWidth, 1), (.actualSize, 4), (.dividedWidth, 4)] {
			let entry = profile.resolve(menu, kind: .remote, mode: mode).entry
			XCTAssertEqual(entry?.trigger, .remote(8))
			XCTAssertEqual(entry?.spec.code, action)
			XCTAssertEqual(profile.resolve(menu, kind: .thumbnail, mode: mode).entry?.spec.code, 0)
		}
		XCTAssertEqual(InputTrigger.eventCode(8, device: .remote, surface: .thumbnail), 8)
		XCTAssertEqual(InputTrigger.decode(mouse(100, 1), domain: .mouse), .drag(0, direction: nil, modifiers: 0))
	}

	func testKeyboardAndOriginalPanel() {
		for surface: InputTriggerKind in [.keyboard, .thumbnail] {
			XCTAssertEqual(ViewerActionResolver.keyboardCode(8, surface: surface), 127)
			XCTAssertEqual(ViewerActionResolver.keyboardCode(127, surface: surface), 127)
			XCTAssertEqual(ViewerActionResolver.keyboardCode(0xF728, surface: surface), 0xF728)
		}
		XCTAssertEqual(ViewerActionResolver.keyboardCode(8, surface: .fullImagePanel), 8)
		XCTAssertTrue(ViewerActionResolver.isPanelSpace(32))
		XCTAssertFalse(ViewerActionResolver.isPanelSpace(8))
		XCTAssertEqual(InputTrigger.keyboardMask([.numericPad, .command], code: 49), 24)
		for code: UInt16 in 0xF700...0xF703 {
			XCTAssertEqual(InputTrigger.keyboardMask([.numericPad, .command, .shift], code: code), 17)
		}
	}

	func testDragUsesReleaseModifiersThenOnlyPlain100() {
		var steps: [Int32] = []
		ViewerActionResolver.search(.directionalDrag, mode: 3, modifier: 202) { layer, mod in
			steps.append(layer * 1000 + mod)
			return false
		}
		XCTAssertEqual(steps, [2202, 202, 2100, 100])
		var profile = InputProfile(["MouseArrayMode3": [mouse(101, 7), mouse(100, 3), mouse(202, 1)],
									"MouseArray": [mouse(202, 2), mouse(100, 4)]])
		for code: Int32 in 1...4 {
			let entry = profile.resolve(drag, kind: .directionalDrag, mode: .dividedWidth).entry
			XCTAssertEqual(entry?.spec.code, code)
			if let entry { profile.remove(entry.id) }
		}
		XCTAssertNil(profile.resolve(drag, kind: .directionalDrag, mode: .dividedWidth).entry)
	}

	func testScrollOnPressAndClickOrDirectionOnRelease() {
		let rows = [mouse(100, 9), mouse(0, 6), mouse(202, 7)] + (100...107).map { mouse($0, 41) }
		let candidates = ViewerActionResolver.scrollBindings(rows)
		XCTAssertEqual(candidates.count, 8)
		for modifier: Int32 in 100...107 {
			XCTAssertTrue(ViewerActionResolver.armsScroll(candidates, button: 0, modifier: modifier, mode: 3))
			XCTAssertFalse(ViewerActionResolver.armsScroll(candidates, button: 0, modifier: modifier, mode: 0))
		}
		let down = BindingLookup(domain: .mouse, code: 0, modifier: 101)
		let profile = InputProfile(["MouseArray": rows, "MouseArrayMode3": rows])
		XCTAssertNil(profile.resolve(down, kind: .dragScroll, mode: .fitWidth).entry)
		XCTAssertEqual(profile.resolve(down, kind: .dragScroll, mode: .dividedWidth).entry?.spec.code, 41)
		XCTAssertEqual(profile.resolve(.init(domain: .mouse, code: 0, modifier: 0), kind: .click, mode: .dividedWidth).entry?.spec.code, 6)
		let changed = InputProfile(["MouseArrayMode3": [mouse(102, 41), mouse(202, 7)]])
		XCTAssertNil(changed.resolve(down, kind: .dragScroll, mode: .actualSize).entry)
		XCTAssertEqual(changed.resolve(drag, kind: .directionalDrag, mode: .actualSize).entry?.spec.code, 7)
	}

	func testMissingAndInvalidActionsExecuteZeroButNumericNoOpsBlock() {
		for action: Any? in [nil, "999"] {
			var row = mouse(202, 1)
			row["action"] = action
			guard case .matchedExecutable(_, 0) = drag.resolve([row], readFromLeft: false) else { return XCTFail() }
		}
		for code in [41, 999] {
			let profile = InputProfile(["MouseArrayMode3": [mouse(202, code), mouse(202, 1)], "MouseArray": [mouse(202, 2)]])
			guard case .matchedNoOp(let entry) = profile.resolve(drag, kind: .directionalDrag, mode: .actualSize) else { return XCTFail() }
			XCTAssertEqual(entry.spec.code, Int32(code))
		}
		let blocked = InputProfile(["KeyArrayMode3": [key("\u{8}", 100, 999)], "KeyArray": [key("\u{8}", 100, 0)]])
		guard case .matchedNoOp = blocked.resolve(menu, kind: .remote, mode: .dividedWidth) else { return XCTFail() }
		guard case .noMatch = blocked.resolve(drag, kind: .directionalDrag, mode: .fitScreen) else { return XCTFail() }
	}

	func testIdentityGroupingAndExplicitReplacement() throws {
		var profile = InputProfile(["KeyArray": [key("a", 0, 13), ["key":"a", "modifier":0, "action":13, "value":0, "switchAction":true]]])
		let entries = profile.entries(.key, .base)
		XCTAssertEqual(profile.groups(.keyboard, layer: .base).count, 1)
		XCTAssertFalse(entries[0].switchAction)
		XCTAssertTrue(entries[1].switchAction)
		let lookup = BindingLookup(domain: .key, code: 97, modifier: 0)
		profile.edit(entries[1].id, changes: ["action": 14])
		XCTAssertEqual(profile.entries(.key, .base).map(\.id), entries.map(\.id))
		XCTAssertNil(profile.entries(.key, .base)[0].fields["value"])
		XCTAssertEqual(profile.resolve(lookup, kind: .keyboard, mode: .fitWidth).entry?.id, entries[0].id)
		profile.remove(entries[0].id)
		XCTAssertEqual(profile.resolve(lookup, kind: .keyboard, mode: .fitWidth).entry?.id, entries[1].id)
		let first = try XCTUnwrap(profile.append(key("b", 0, 3), domain: .key, layer: .mode2))
		let override = try XCTUnwrap(profile.overrideBase(entries[1].id, in: .mode2, changes: ["action": 4]))
		XCTAssertEqual(profile.entries(.key, .mode2).map(\.id), [first, override])
		XCTAssertEqual(profile.entries(.key, .base)[0].spec.code, 14)
	}

	func testActionMetadata() {
		for domain in BindingDomain.allCases {
			for code: Int32 in 0...70 {
				let spec = ActionSpec(domain: domain, fields: ["action": code])
				XCTAssertEqual(spec.supportsDirectionReverse, ViewerActionResolver.mirror(code, domain: domain) != nil)
			}
		}
		let split = ActionSpec(domain: .mouse, fields: mouse(0, 0))
		XCTAssertEqual(split.preview(readFromLeft: false), "通常閲覧時・右から左のとき：画面左半分クリック＝次のページ / 画面右半分クリック＝前のページ")
		XCTAssertTrue(split.preview(readFromLeft: true)?.contains("画面左半分クリック＝前のページ") == true)
		let scroll = ActionSpec(domain: .mouse, fields: mouse(100, 41))
		XCTAssertEqual(scroll.allowedNewLayers, [.mode2, .mode3])
		XCTAssertEqual(scroll.allowedNewTriggers, [.dragScroll])
		let skip = ActionSpec(domain: .key, fields: key("a", 0, 13)).parameter
		XCTAssertEqual(skip?.initial, 10)
		XCTAssertEqual(skip?.effective(nil), 0)
	}

	private var six: BindingArrays {
		var arrays: BindingArrays = [:]
		for layer in BindingLayer.allCases {
			arrays[BindingDomain.key.defaultsKey(layer)] = [
				["key":"a", "modifier":0, "action":13, "keyname":"old", "other":true, "value":NSNumber(value: Float(1.5))],
				key("\u{8}", 100, 1), key("b", 16, 2), key(" ", 100, 4)
			]
			arrays[BindingDomain.mouse.defaultsKey(layer)] = [mouse(600, 999), mouse(1000, 0, button: 999)]
		}
		return arrays
	}

	func testLosslessRoundTripAndPatch() {
		let original = six
		var profile = InputProfile(original)
		XCTAssertFalse(profile.hasChanges)
		XCTAssertEqual(profile.arrays as NSDictionary, original as NSDictionary)
		for entry in profile.entries(.mouse, .base) { XCTAssertEqual(entry.trigger, .raw(.mouse, entry.fields as NSDictionary)) }
		XCTAssertEqual(profile.entries(.mouse, .base)[0].spec.action, .raw(999))
		let id = profile.entries(.key, .mode3)[0].id
		profile.edit(id, changes: ["action":14])
		XCTAssertEqual(Array(profile.changes.keys), ["KeyArrayMode3"])
		let row = profile.entries(.key, .mode3)[0]
		XCTAssertEqual(row.originalIndex, 0)
		XCTAssertEqual(row.fields["keyname"] as? String, "old")
		XCTAssertEqual(row.fields["other"] as? Bool, true)
		XCTAssertNil(row.fields["switchAction"])
		XCTAssertEqual(String(cString: (row.fields["value"] as! NSNumber).objCType), "f")
	}

	func testDeviceResetAndCancel() throws {
		for device: InputDevice in [.keyboard, .remote] {
			var profile = InputProfile(six)
			var defaults: BindingArrays = [:]
			for layer in BindingLayer.allCases { defaults[BindingDomain.key.defaultsKey(layer)] = [key("x", 1, 3), key("\u{8}", 100, 5)] }
			let before = profile
			profile.reset(device, defaults: defaults)
			for layer in BindingLayer.allCases {
				let updated = profile.entries(.key, layer)
				XCTAssertEqual(updated.filter { $0.device != device }.map(\.id), before.entries(.key, layer).filter { $0.device != device }.map(\.id))
				XCTAssertEqual(updated.filter { $0.device == device }.map { $0.spec.code }, [device == .keyboard ? 3 : 5])
			}
		}
		let name = UUID().uuidString
		let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
		defer { defaults.removePersistentDomain(forName: name) }
		defaults.setPersistentDomain(six, forName: name)
		let editor = InputBindingEditor()
		editor.begin(six)
		XCTAssertFalse(editor.hasChanges)
		editor.reset(.remote, defaults: [:])
		editor.reset(.mouse, defaults: [:])
		XCTAssertTrue(editor.hasChanges)
		editor.cancel()
		editor.commit(to: defaults)
		XCTAssertEqual(defaults.persistentDomain(forName: name) as NSDictionary?, six as NSDictionary)
	}

	func testEditorOnlyPersistsBindingFieldsAndResolvesAfterRemoval() throws {
		let name = UUID().uuidString
		let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
		defer { defaults.removePersistentDomain(forName: name) }
		let editor = InputBindingEditor()
		editor.begin(six)
		XCTAssertNil(editor.append(mouse(100, 41), device: .mouse, layer: 0))
		let id = try XCTUnwrap(editor.append(mouse(107, 41), device: .mouse, layer: 2))
		XCTAssertEqual(editor.resolve(.mouse, code: 0, modifier: 107, kind: .dragScroll, mode: 3, readFromLeft: false)?["id"] as? UUID, id)
		XCTAssertTrue(editor.remove(id))
		XCTAssertNil(editor.resolve(.mouse, code: 0, modifier: 107, kind: .dragScroll, mode: 3, readFromLeft: false))
		XCTAssertFalse(editor.hasChanges)
		let fields = key("z", 0, 3)
		XCTAssertNotNil(editor.append(fields, device: .keyboard, layer: 1))
		editor.commit(to: defaults)
		let saved = try XCTUnwrap(defaults.persistentDomain(forName: name))
		XCTAssertEqual(Array(saved.keys), ["KeyArrayMode2"])
		XCTAssertEqual((saved["KeyArrayMode2"] as? [NSDictionary])?.last, fields as NSDictionary)
	}

	func testMenuRequiresExactlyOneUTF16UnitAndHonorsFirstUse() {
		let rows = [key("ab", 0, 2), key("a", 0, 3), key("a", 0, 2), key(" ", 100, 2), key("b", 0, 2)]
		XCTAssertEqual(ViewerActionResolver.resolveKeyAction(character: 97, modifier: 0, bindings: rows, readFromLeft: false)?.action, 2)
		XCTAssertEqual(ViewerActionResolver.menuBinding(action: 2, bindings: rows, readFromLeft: false)?["key"] as? String, "b")
	}

	func testActionSectionsCoverBothCatalogsOnce() {
		for (domain, last) in [(BindingDomain.key, Int32(58)), (.mouse, 70)] {
			for layer in BindingLayer.allCases {
				let codes = InputSection.sections(for: domain, layer: layer).flatMap { $0.codes(domain) }
				XCTAssertEqual(codes.sorted(), Array(0...last))
			}
		}
		XCTAssertEqual(InputSection.sections(for: .key, layer: .base).first?.keys, [0, 1, 9, 8])
		XCTAssertEqual(InputSection.sections(for: .key, layer: .mode2).first?.keys, [0, 1, 30, 31, 9, 8])
		XCTAssertEqual(InputSection.sections(for: .key, layer: .mode3).first?.keys, [32, 33, 30, 31, 0, 1, 9, 8])
		XCTAssertEqual(InputSection.all.first { $0.name == "Bookmarks" }?.keys, [10, 6, 7])
	}

	func testColumnsUseTheKeyAndIgnoreModifiersAndKeyboardLayout() {
		for flags: Int32 in [0, 1, 2, 4, 8, 16, 31] {
			for code: UInt16 in 0xF700...0xF703 {
				XCTAssertEqual(InputKeyColumn(.keyboard(code, flags)), .arrows)
			}
			for code: UInt16 in [48, 90, 122, 0x3042, 0x00E9, 0x0430] {
				XCTAssertEqual(InputKeyColumn(.keyboard(code, flags)), .characters)
			}
			for code: UInt16 in [3, 9, 13, 25, 32, 127, 0xF704, 0xF72C, 0xF72D] {
				XCTAssertEqual(InputKeyColumn(.keyboard(code, flags)), .other)
			}
		}
	}

	func testSearchAcceptsModifierNamesAndLiteralPlus() {
		XCTAssertTrue(InputSearch("cmd+1").matchesKey("⌘1"))
		XCTAssertTrue(InputSearch("Ctrl + F").matchesKey("⌃F"))
		XCTAssertTrue(InputSearch("シフト＋左").matchesKey("⇧←"))
		XCTAssertTrue(InputSearch("+").matchesKey("+"))
		XCTAssertFalse(InputSearch("+").matchesKey("Z"))
	}

	func testSingleLetterSearchMatchesTheKeyRegardlessOfModifiers() {
		for text in ["b", "B", " Ｂ "] {
			let query = InputSearch(text)
			XCTAssertTrue(query.matchesKey("B"))
			XCTAssertTrue(query.matchesKey("⌃⌥⇧⌘B"))
			XCTAssertFalse(query.matchesKey("⇥"))
			XCTAssertFalse(query.matchesKey("⇧⇥"))
			XCTAssertFalse(query.matches("Bookmarks"))
		}
		XCTAssertFalse(InputSearch("s").matchesKey("Space"))
		XCTAssertFalse(InputSearch("e").matchesKey("⇧Space"))
		XCTAssertFalse(InputSearch("f").matchesKey("F1"))
		XCTAssertFalse(InputSearch("c").matchesKey("⌘1"))
		XCTAssertFalse(InputSearch("h").matchesKey("Hold ⌘"))
		XCTAssertTrue(InputSearch("w").matchesKey("⌘W"))
		XCTAssertTrue(InputSearch("tab").matchesKey("⇧⇥"))
		XCTAssertTrue(InputSearch("book").matches("Bookmarks"))
		XCTAssertTrue(InputSearch("本").matches("本とフォルダ"))
		XCTAssertTrue(InputSearch("b", device: .mouse).matchesKey("Button 4"))
		XCTAssertTrue(InputSearch("b", device: .remote).matches("Previous Bookmark"))
	}

	func testVisibleBindingsKeepLocalConflictsAndOnlyEffectiveInheritedShortcuts() {
		let rows = [key("z", 0, 0), key("z", 0, 1), key("x", 0, 1), key("\u{8}", 100, 0)]
		let overrides = [key("x", 0, 27), key("x", 0, 99)]
		let profile = InputProfile(["KeyArray": rows, "KeyArrayMode2": overrides])
		XCTAssertEqual(profile.displayedEntries(.keyboard, layer: .base).map { $0.spec.code }, [0, 1, 1])
		XCTAssertEqual(profile.displayedEntries(.keyboard, layer: .mode2).map { $0.spec.code }, [27, 99, 0])
		XCTAssertEqual(profile.displayedEntries(.keyboard, layer: .mode3).map { $0.spec.code }, [0, 1])
		XCTAssertFalse(profile.hasChanges)
		XCTAssertEqual(profile.entries(.key, .base).map(\.fields) as NSArray, rows as NSArray)
	}
}
