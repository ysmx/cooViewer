import XCTest

final class ShortcutMigrationTests: XCTestCase {
	private final class RejectingDefaults: UserDefaults {
		var rejectedKey: String?

		override func set(_ value: Any?, forKey key: String) {
			if key != rejectedKey { super.set(value, forKey: key) }
		}

		override func set(_ value: Bool, forKey key: String) {
			if key != rejectedKey { super.set(value, forKey: key) }
		}
	}

	private let suite = "cooViewerTests.shortcuts." + UUID().uuidString
	private lazy var settings = UserDefaults(suiteName: suite)!
	private let remote: BindingFields = ["key": "\u{8}", "modifier": 100, "action": 13, "value": 17]

	override func tearDown() {
		settings.removePersistentDomain(forName: suite)
		super.tearDown()
	}

	private func binding(_ key: String, _ modifier: Int, _ action: Int, _ value: Int? = nil, reverse: Bool = false) -> BindingFields {
		var result: BindingFields = ["key": key, "modifier": modifier, "action": action, "keyname": "legacy " + key]
		result["value"] = value
		if reverse { result["switchAction"] = true }
		return result
	}

	// Start with the shipped 1.7.9 keys. Earlier releases differed only in
	// fullscreen, switchback, hierarchy navigation and the vertical shortcuts.
	private func legacy(_ version: String, commandOnly: Bool = false) -> BindingArrays {
		let url = Bundle(for: type(of: self)).url(forResource: "Keyboard-1.7.9", withExtension: "json")!
		var tables = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! BindingArrays
		var common = tables["KeyArray"]!
		common.removeAll { row in
			let action = row["action"] as! Int
			if action == 49 { return version < "1.6.0" }
			if [53, 54].contains(action) { return version < "1.7.6" }
			if [8, 9, 35, 36, 55, 56, 57, 58].contains(action) {
				return version < "1.7.9" || commandOnly && row["key"] as? String == "\u{7f}"
			}
			return false
		}
		if version < "1.7.9" {
			let up = "\u{f700}", down = "\u{f701}"
			common += [binding(down, 0, 6), binding(up, 0, 7), binding("c", 4, 8), binding(down, 4, 8),
					   binding("d", 4, 9), binding(up, 4, 9), binding("C", 5, 35), binding(down, 5, 35),
					   binding("D", 5, 36), binding(up, 5, 36)]
		}
		tables["KeyArray"] = common
		return tables
	}

	private var factory: BindingArrays {
		["KeyArray": [binding("c", 0, 54), binding("b", 2, 10), binding("x", 100, 0)],
		 "KeyArrayMode2": [binding("s", 0, 31, 20)], "KeyArrayMode3": [binding("a", 0, 32, 20)]]
	}

	private func load(_ fields: BindingArrays, version: String = "1.7.9", commandOnly: Bool = false) {
		settings.setPersistentDomain(fields, forName: suite)
		settings.set(version, forKey: "Version")
		settings.set(commandOnly, forKey: "DidRemoveDefaultParentDeleteBinding")
	}

	private func current() -> BindingArrays {
		settings.dictionaryWithValues(forKeys: ShortcutMigration.tables) as! BindingArrays
	}

	private let releases = ["1.3.9"] + [(4, 4), (5, 3), (6, 1), (7, 9)].flatMap { minor, last in
		(0...last).map { "1.\(minor).\($0)" }
	}

	func testEachLegacyGenerationMigratesOnceAndCanBeRestored() throws {
		for version in releases + ["1.8.0b9", "1.8.0b16"] {
			let commandOnly = version == "1.8.0b16"
			var old = legacy(version, commandOnly: commandOnly)
			old["KeyArray"]!.append(binding("c", 0, 6))
			old["KeyArray"]!.reverse()
			var data = old
			for table in ShortcutMigration.tables { data[table]!.insert(remote, at: 1) }
			data["MouseArray"] = [["button": 2, "action": 7, "modifier": 0]]
			load(data, version: version, commandOnly: commandOnly)
			let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory), version)
			XCTAssertFalse(choice.plan.customized, version)
			XCTAssertEqual(ShortcutMigration.keyboard(current()) as NSDictionary, old as NSDictionary)
			XCTAssertTrue(choice.choose(.carryOver(replacing: []), in: settings))
			XCTAssertTrue(ShortcutMigration.isComplete(settings), version)
			let previous = try XCTUnwrap(ShortcutMigration.previousKeyboard(settings))
			XCTAssertEqual(previous as NSDictionary, old as NSDictionary)
			let current = settings.dictionaryWithValues(forKeys: Array(data.keys)) as! BindingArrays
			XCTAssertEqual(current["MouseArray"]! as NSArray, data["MouseArray"]! as NSArray)
			for table in ShortcutMigration.tables {
				let rows = try XCTUnwrap(current[table])
				XCTAssertEqual(rows.filter { BindingDomain.key.device($0) == .remote } as NSArray, [remote] as NSArray)
				XCTAssertEqual(rows.filter { BindingDomain.key.device($0) == .keyboard } as NSArray,
							   factory[table]!.filter { BindingDomain.key.device($0) == .keyboard } as NSArray)
			}
			let editor = InputBindingEditor()
			editor.begin(current)
			editor.loadHistory(settings)
			editor.restoreKeyboard()
			editor.commit(to: settings)
			XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
			XCTAssertEqual(ShortcutMigration.history(settings)?.usingPrevious, true)
			for table in ShortcutMigration.tables {
				let rows = try XCTUnwrap(settings.array(forKey: table) as? [BindingFields])
				XCTAssertEqual(rows.filter { BindingDomain.key.device($0) == .keyboard } as NSArray, old[table]! as NSArray)
				XCTAssertEqual(rows.filter { BindingDomain.key.device($0) == .remote } as NSArray, [remote] as NSArray)
			}
		}
	}

	func testResumeAfterAnySubsetOfTablesWasSaved() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]!.reverse()
		let duplicate = old["KeyArrayMode2"]![0]
		old["KeyArrayMode2"]!.append(duplicate)
		let target = factory.mapValues { rows in rows.filter { BindingDomain.key.device($0) == .keyboard } }
		for mask in 0..<(1 << ShortcutMigration.tables.count) {
			var partial = old
			for (index, table) in ShortcutMigration.tables.enumerated() {
				if mask & (1 << index) != 0 { partial[table] = target[table] }
				partial[table]!.insert(remote, at: 1)
			}
			partial["MouseArray"] = [["button": 2, "modifier": 0, "action": 7]]
			load(partial)
			settings.set(old, forKey: ShortcutMigration.backup)
			let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
			XCTAssertTrue(choice.choose(.carryOver(replacing: []), in: settings))
			XCTAssertTrue(settings.bool(forKey: ShortcutMigration.completed), "mask \(mask)")
			XCTAssertEqual(try XCTUnwrap(ShortcutMigration.previousKeyboard(settings)) as NSDictionary, old as NSDictionary)
			XCTAssertEqual(settings.array(forKey: "MouseArray")! as NSArray, partial["MouseArray"]! as NSArray)
			for table in ShortcutMigration.tables {
				var expected = target[table]!
				expected.insert(remote, at: 1)
				XCTAssertEqual(settings.array(forKey: table)! as NSArray, expected as NSArray, "\(table), mask \(mask)")
			}
			let installed = settings.persistentDomain(forName: suite)!
			XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
			XCTAssertEqual(settings.persistentDomain(forName: suite)! as NSDictionary, installed as NSDictionary)
		}
	}

	func testRejectedWritesRetryOnlyTheConfirmedChoice() throws {
		let defaults = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		var old = legacy("1.7.9")
		old["KeyArray"]!.append(binding("n", 4, 0))
		old["KeyArray"]!.removeAll { $0["key"] as? String == "c" }
		let transaction = "PendingKeyboardTransition18"
		for key in [transaction] + ShortcutMigration.tables + ["KeyboardTransition18", ShortcutMigration.completed] {
			load(old)
			defaults.rejectedKey = key
			let choice = try XCTUnwrap(ShortcutMigration.prepare(defaults, factory: factory))
			let selected: Set<ShortcutKey> = [ShortcutKey(99)]
			let target = choice.plan.merged(replacing: selected)
			XCTAssertFalse(choice.choose(.carryOver(replacing: selected), in: defaults), key)
			XCTAssertFalse(ShortcutMigration.isComplete(defaults), key)
			if key == transaction || ShortcutMigration.tables.contains(key) {
				XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
			}
			defaults.rejectedKey = nil
			if key == transaction {
				// There was no durable decision. The next launch asks again.
				XCTAssertNotNil(ShortcutMigration.prepare(settings, factory: factory))
				continue
			}
			settings.set("1.8.0", forKey: "Version")
			XCTAssertNil(ShortcutMigration.prepare(settings, factory: [:]))
			XCTAssertTrue(ShortcutMigration.isComplete(settings))
			XCTAssertEqual(try XCTUnwrap(ShortcutMigration.previousKeyboard(settings)) as NSDictionary, old as NSDictionary)
			XCTAssertEqual(current() as NSDictionary, target as NSDictionary, key)
		}
	}

	func testRecoveryRefusesToReplaceALaterEdit() throws {
		let defaults = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		load(legacy("1.7.9"))
		let choice = try XCTUnwrap(ShortcutMigration.prepare(defaults, factory: factory))
		defaults.rejectedKey = "KeyArrayMode3"
		XCTAssertFalse(choice.choose(.carryOver(replacing: []), in: defaults))
		var edited = current()
		edited["KeyArrayMode2"]!.append(binding("p", 4, 1))
		settings.set(edited["KeyArrayMode2"], forKey: "KeyArrayMode2")
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(current() as NSDictionary, edited as NSDictionary)
		XCTAssertFalse(choice.choose(.carryOver(replacing: []), in: defaults))
	}

	func testReapplyingAfterRestoreRetainsCustomKeysAndRespectsCancel() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]! += [binding("n", 4, 0), binding("p", 4, 1)]
		load(old)
		let offer = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertTrue(offer.plan.customized)
		XCTAssertTrue(offer.plan.conflicts.isEmpty)
		XCTAssertTrue(offer.choose(.carryOver(replacing: []), in: settings))
		let editor = InputBindingEditor()
		editor.begin(current())
		editor.loadHistory(settings)
		editor.restoreKeyboard()
		XCTAssertTrue(editor.commit(to: settings))
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
		for save in [false, true] {
			editor.begin(current())
			editor.loadHistory(settings)
			XCTAssertNotNil(editor.append(binding("j", 4, 0), device: .keyboard, layer: 0))
			let plan = try XCTUnwrap(editor.migrationPlan(factory: factory))
			editor.apply(plan, decision: .carryOver(replacing: []))
			XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
			if save { XCTAssertTrue(editor.commit(to: settings)) }
			else { editor.cancel() }
		}
		XCTAssertEqual(ShortcutMigration.history(settings)?.usingPrevious, false)
		for key in ["n", "p", "j"] {
			XCTAssertTrue(current()["KeyArray"]!.contains { $0["key"] as? String == key && $0["modifier"] as? Int == 4 })
		}
		editor.begin(current())
		editor.loadHistory(settings)
		editor.restoreKeyboard()
		XCTAssertTrue(editor.commit(to: settings))
		XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
		XCTAssertEqual(ShortcutMigration.history(settings)?.usingPrevious, true)
	}

	func testCustomKeysSurviveNewScrollOverridesInEveryMode() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]!.removeAll { $0["key"] as? String == "w" }
		old["KeyArray"]! += [binding("w", 0, 18), binding("w", 0, 11)]
		old["KeyArrayMode2"]!.append(binding("v", 0, 11))
		var standard = factory
		standard["KeyArray"]! += [binding("w", 0, 9), binding("v", 0, 42)]
		standard["KeyArrayMode2"]!.append(binding("w", 0, 30, 20))
		standard["KeyArrayMode3"]!.append(binding("w", 0, 30, 20))
		load(old)
		let plan = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: standard)).plan
		XCTAssertEqual(plan.conflicts.map(\.key), [ShortcutKey(118), ShortcutKey(119)])
		XCTAssertEqual(plan.conflicts.last?.choices.count, 3)
		func actions(_ trigger: Int32, _ rows: BindingArrays) -> [Int32] {
			let profile = InputProfile(rows)
			return [ViewerMode.fitScreen, .fitWidth, .actualSize, .dividedWidth].compactMap {
				profile.resolve(BindingLookup(domain: .key, code: trigger, modifier: 0), kind: .keyboard, mode: $0).entry?.spec.code
			}
		}
		let carried = plan.merged()
		XCTAssertEqual(actions(119, carried), [18, 18, 18, 18])
		XCTAssertEqual(carried["KeyArray"]!.filter { $0["key"] as? String == "w" }.count, 2)
		XCTAssertEqual(actions(118, carried), [42, 11, 42, 42])
		let replaced = plan.merged(replacing: [ShortcutKey(119)])
		XCTAssertEqual(actions(119, replaced), [9, 30, 30, 30])
		XCTAssertEqual(actions(118, replaced), [42, 11, 42, 42])
	}

	func testSwitchingACommonShortcutAlsoInstallsAMatchingZoomOverride() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]!.removeAll { $0["key"] as? String == "w" }
		old["KeyArray"]!.append(binding("w", 0, 30, 20))
		var standard = factory
		standard["KeyArray"]!.append(binding("w", 0, 9))
		standard["KeyArrayMode2"]!.append(binding("w", 0, 30, 20))
		load(old)
		let plan = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: standard)).plan
		let conflict = try XCTUnwrap(plan.conflicts.first)
		XCTAssertNotNil(conflict.change(in: .fitScreen))
		XCTAssertNil(conflict.change(in: .fitWidth))
		let updated = InputProfile(plan.merged(replacing: [ShortcutKey(119)]))
		let key = BindingLookup(domain: .key, code: 119, modifier: 0)
		XCTAssertEqual(updated.resolve(key, kind: .keyboard, mode: .fitScreen).entry?.spec.code, 9)
		XCTAssertEqual(updated.resolve(key, kind: .keyboard, mode: .fitWidth).entry?.spec.code, 30)
	}

	func testChoiceListsOnlyModesWhereTheEffectiveActionChanges() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]!.append(binding("v", 0, 18))
		old["KeyArrayMode2"]!.append(binding("v", 0, 42))
		var standard = factory
		standard["KeyArray"]!.append(binding("v", 0, 42))
		load(old)
		let plan = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: standard)).plan
		let conflict = try XCTUnwrap(plan.conflicts.first)
		XCTAssertEqual(conflict.key, ShortcutKey(118))
		let query = BindingLookup(domain: .key, code: 118, modifier: 0)
		let after = InputProfile(plan.merged(replacing: [conflict.key]))
		let before = InputProfile(plan.merged())
		for mode in ViewerMode.allCases {
			let change = conflict.change(in: mode)
			let current = before.resolve(query, kind: .keyboard, mode: mode).entry?.spec.code
			let proposed = after.resolve(query, kind: .keyboard, mode: mode).entry?.spec.code
			XCTAssertEqual(current == proposed, mode == .fitWidth)
			XCTAssertEqual(change == nil, current == proposed)
			if let change {
				XCTAssertEqual(change.current?.action, current)
				XCTAssertEqual(change.standard.action, proposed)
			}
		}
	}

	func testDeletionAmountDirectionAndCustomZoomAreEdits() throws {
		var old = legacy("1.7.9")
		old["KeyArray"]!.removeAll { $0["key"] as? String == "c" || $0["key"] as? String == "\t" }
		old["KeyArray"]! += [binding("\t", 0, 13, 5), binding("j", 0, 37)]
		old["KeyArray"]![old["KeyArray"]!.count - 1]["value"] = 1.25
		old["KeyArray"]![0]["switchAction"] = false
		var standard = factory
		standard["KeyArray"]! += [binding("\t", 0, 13, 10), binding("z", 0, 0, reverse: true)]
		load(old)
		let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: standard))
		XCTAssertEqual(choice.plan.conflicts.map(\.key), [ShortcutKey(99)])
		let merged = choice.plan.merged()["KeyArray"]!
		XCTAssertFalse(merged.contains { $0["key"] as? String == "c" })
		XCTAssertEqual(merged.first { $0["key"] as? String == "j" }?["value"] as? Double, 1.25)
		XCTAssertEqual(merged.first { $0["key"] as? String == "\t" }?["value"] as? Int, 5)
		XCTAssertEqual(merged.first { $0["key"] as? String == "z" }?["switchAction"] as? Bool, false)
		XCTAssertTrue(choice.choose(.carryOver(replacing: [ShortcutKey(99)]), in: settings))
		XCTAssertTrue(current()["KeyArray"]!.contains { $0["key"] as? String == "c" && $0["action"] as? Int == 54 })
	}

	func testResumeNeverOverwritesAnEditOrACompletedRestore() {
		let old = legacy("1.7.9")
		for table in ShortcutMigration.tables {
			var edited = old
			edited["KeyArray"] = factory["KeyArray"]
			edited[table]![0]["key"] = "j"
			load(edited)
			settings.set(old, forKey: ShortcutMigration.backup)
			_ = ShortcutMigration.prepare(settings, factory: factory)
			XCTAssertFalse(settings.bool(forKey: ShortcutMigration.pending))
			for key in ShortcutMigration.tables {
				XCTAssertEqual(settings.array(forKey: key)! as NSArray, edited[key]! as NSArray)
			}
			XCTAssertEqual(settings.dictionary(forKey: ShortcutMigration.backup)! as NSDictionary, old as NSDictionary)
		}

		load(old)
		settings.set(old, forKey: ShortcutMigration.backup)
		settings.set(true, forKey: ShortcutMigration.completed)
		_ = ShortcutMigration.prepare(settings, factory: factory)
		XCTAssertFalse(settings.bool(forKey: ShortcutMigration.pending))
		for key in ShortcutMigration.tables {
			XCTAssertEqual(settings.array(forKey: key)! as NSArray, old[key]! as NSArray)
		}
	}

	func testNeitherCustomNorUnrecognizableBindingsChangeBeforeConfirmation() {
		let edits: [(inout [BindingFields]) -> Void] = [
			{ $0.removeLast() }, { $0.removeAll() }, { $0.append(self.binding("?", 1, 11)) },
			{ $0[0]["value"] = 35 }, { $0[0]["switchAction"] = !($0[0]["switchAction"] as? Bool ?? false) },
			{ $0[0]["unknown"] = 0 }, { $0[0]["modifier"] = 5 }, { $0[0]["action"] = 49 },
			{ $0[0]["key"] = "?" }, { $0[0].removeValue(forKey: "key") },
			{ var duplicate = $0[0]; duplicate["action"] = 11; $0.append(duplicate) }
		]
		for table in ShortcutMigration.tables {
			for edit in edits {
				var fields = legacy("1.7.9")
				edit(&fields[table]!)
				load(fields)
				_ = ShortcutMigration.prepare(settings, factory: factory)
				XCTAssertFalse(settings.bool(forKey: ShortcutMigration.pending))
				XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
				for key in ShortcutMigration.tables { XCTAssertEqual(settings.array(forKey: key)! as NSArray, fields[key]! as NSArray) }
			}
		}
	}

	func testMissingTableUnknownVersionAndIntentionalDeletionAreNotGuessed() {
		for version in ["", "2.0.0", "1.8.0b17", "1.7.9"] {
			var fields = legacy("1.7.9")
			if version == "1.7.9" { fields.removeValue(forKey: "KeyArrayMode3") }
			load(fields, version: version)
			XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
			XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
		}
		load(legacy("1.7.9", commandOnly: true))
		XCTAssertTrue(ShortcutMigration.prepare(settings, factory: factory)?.plan.customized == true)
		XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
	}

	func testUnreadAutomaticUpdateCanBeRestoredButEditedKeysAreNeverReplaced() throws {
		let old = legacy("1.7.9")
		let target = ShortcutMigration.keyboard(factory)
		for edit in [false, true] {
			load(target, version: "1.8.0")
			settings.set(old, forKey: ShortcutMigration.backup)
			settings.set(true, forKey: ShortcutMigration.completed)
			settings.set(true, forKey: ShortcutMigration.pending)
			if edit {
				settings.set(target["KeyArray"]! + [binding("n", 4, 0)], forKey: "KeyArray")
				XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
				XCTAssertEqual(current()["KeyArray"]!.last?["key"] as? String, "n")
			} else {
				let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
				XCTAssertTrue(choice.choose(.useDefaults, in: settings))
				XCTAssertEqual(current() as NSDictionary, target as NSDictionary)
				let editor = InputBindingEditor()
				editor.begin(current())
				editor.loadHistory(settings)
				editor.restoreKeyboard()
				XCTAssertTrue(editor.commit(to: settings))
				XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
				XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
			}
			XCTAssertFalse(settings.bool(forKey: ShortcutMigration.pending))
		}
	}

	private func editorForSavedKeys(_ defaults: UserDefaults) -> InputBindingEditor {
		let editor = InputBindingEditor()
		editor.begin(current())
		editor.loadHistory(defaults)
		return editor
	}

	private func resolved(_ arrays: BindingArrays, _ key: ShortcutKey, _ mode: ViewerMode) -> Int32? {
		let lookup = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
		return InputProfile(arrays).resolve(lookup, kind: .keyboard, mode: mode).entry?.spec.code
	}

	func testBetaCheckWithoutMigrationStillOffersCustomizedLegacyKeys() throws {
		var personal = legacy("1.7.9")
		personal["KeyArray"]!.append(binding("n", 4, 0))
		load(personal, version: "1.8.0b16")
		settings.set(true, forKey: ShortcutMigration.completed)

		let offer = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(current() as NSDictionary, personal as NSDictionary)
		XCTAssertTrue(offer.choose(.carryOver(replacing: []), in: settings))
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(resolved(current(), ShortcutKey(110, 4), .fitWidth), 0)
		let editor = editorForSavedKeys(settings)
		editor.restoreKeyboard()
		XCTAssertTrue(editor.commit(to: settings))
		XCTAssertEqual(current() as NSDictionary, personal as NSDictionary)

		for personalized in [false, true] {
			var updated = factory
			if personalized { updated["KeyArray"]!.append(binding("j", 4, 0)) }
			load(updated, version: "1.8.0b16")
			settings.set(true, forKey: ShortcutMigration.completed)
			XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
			XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
		}
	}

	func testBetaThatReplacedTheVersionPreservesOnlyPersonalChangesForEveryRelease() throws {
		for version in releases {
			var personal = legacy(version)
			personal["KeyArray"]!.append(binding("n", 4, 0))
			load(personal, version: version)
			let direct = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
			load(personal, version: "1.8.0b16")
			settings.set(true, forKey: ShortcutMigration.completed)
			let throughBeta = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory), version)
			XCTAssertEqual(throughBeta.plan.customizations, [Keymap.Slot(.base, ShortcutKey(110, 4))], version)
			XCTAssertTrue(throughBeta.plan.conflicts.isEmpty, version)
			XCTAssertEqual(throughBeta.plan.merged() as NSDictionary, direct.plan.merged() as NSDictionary, version)
		}
	}

	func testAnAmbiguousBetaWithNoIdentifiableKeysIsLeftAlone() {
		let data = ["KeyArray": [binding("n", 4, 0)], "KeyArrayMode2": [], "KeyArrayMode3": []]
		load(data, version: "1.8.0b16")
		settings.set(true, forKey: ShortcutMigration.completed)
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(current() as NSDictionary, data as NSDictionary)
		XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
	}

	func testRestoredBetaKeepsReapplyAvailableAcrossAnEditAndRelaunch() throws {
		let old = legacy("1.7.9")
		load(old, version: "1.8.0b16")
		settings.set(true, forKey: ShortcutMigration.completed)
		settings.set(old, forKey: ShortcutMigration.backup)
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		let editor = editorForSavedKeys(settings)
		XCTAssertEqual(editor.history?.usingPrevious, true)
		XCTAssertNotNil(editor.append(binding("j", 4, 0), device: .keyboard, layer: 0))
		XCTAssertTrue(editor.commit(to: settings))
		let reopened = editorForSavedKeys(settings)
		let plan = try XCTUnwrap(reopened.migrationPlan(factory: factory))
		XCTAssertEqual(resolved(plan.merged(), ShortcutKey(106, 4), .actualSize), 0)
		XCTAssertEqual(ShortcutMigration.previousKeyboard(settings) as NSDictionary?, old as NSDictionary)
	}

	func testDeletingZoomOverrideMakesInheritedArrowPartOfCommonConflict() throws {
		let arrow = "\u{f700}", key = ShortcutKey(0xf700)
		var old = legacy("1.7.8")
		for table in ["KeyArray", "KeyArrayMode2"] {
			old[table]!.removeAll { $0["key"] as? String == arrow && $0["modifier"] as? Int == 0 }
		}
		old["KeyArray"]!.append(binding(arrow, 0, 0))
		load(old, version: "1.7.8")
		let standard = legacy("1.7.9")
		let plan = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: standard)).plan
		let conflict = try XCTUnwrap(plan.conflicts.first { $0.key == key })
		let keep = plan.merged(), replace = plan.merged(replacing: [key])
		XCTAssertEqual(resolved(keep, key, .fitWidth), 0)
		XCTAssertEqual(resolved(replace, key, .fitWidth), 30)
		for mode in ViewerMode.allCases {
			let before = resolved(keep, key, mode), after = resolved(replace, key, mode)
			let change = conflict.change(in: mode)
			XCTAssertEqual(after, resolved(standard, key, mode))
			XCTAssertEqual(change == nil, before == after)
			if before != after {
				XCTAssertEqual(change?.current?.action, before)
				XCTAssertEqual(change?.standard.action, after)
			}
		}
	}

	func testRejectedHistoryCannotLoseTheOriginalDuringAnOrdinaryEdit() throws {
		let old = legacy("1.7.9")
		load(old)
		let d = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		let offer = try XCTUnwrap(ShortcutMigration.prepare(d, factory: factory))
		d.rejectedKey = "KeyboardTransition18"
		XCTAssertFalse(offer.choose(.useDefaults, in: d))
		XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
		d.rejectedKey = nil
		let editor = editorForSavedKeys(d)
		XCTAssertNotNil(editor.append(binding("j", 4, 0), device: .keyboard, layer: 0))
		XCTAssertTrue(editor.commit(to: d))
		XCTAssertNil(ShortcutMigration.prepare(d, factory: factory))
		XCTAssertEqual(resolved(current(), ShortcutKey(106, 4), .fitScreen), 0)
		XCTAssertEqual(ShortcutMigration.previousKeyboard(d) as NSDictionary?, old as NSDictionary)
		let reopened = editorForSavedKeys(d)
		XCTAssertEqual(reopened.history?.usingPrevious, true)
		let retry = try XCTUnwrap(reopened.migrationPlan(factory: factory))
		reopened.apply(retry, decision: .carryOver(replacing: []))
		XCTAssertTrue(reopened.commit(to: d))
		XCTAssertEqual(resolved(current(), ShortcutKey(106, 4), .fitScreen), 0)
		let restore = editorForSavedKeys(d)
		restore.restoreKeyboard()
		XCTAssertTrue(restore.commit(to: d))
		XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
	}

	func testRestoreAndReapplyInOneSheetStillCommitAllLayersTogether() throws {
		var standard = factory
		standard["KeyArray"]!.append(binding("w", 0, 9))
		for table in ["KeyArrayMode2", "KeyArrayMode3"] { standard[table]!.append(binding("w", 0, 30, 20)) }
		var old = legacy("1.7.9")
		old["KeyArray"]!.removeAll { $0["key"] as? String == "w" }
		old["KeyArray"]!.append(binding("w", 0, 54))
		load(old)
		let d = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		let offer = try XCTUnwrap(ShortcutMigration.prepare(d, factory: standard))
		XCTAssertTrue(offer.choose(.carryOver(replacing: []), in: d))
		let saved = current()
		let editor = editorForSavedKeys(d)
		editor.restoreKeyboard()
		let plan = try XCTUnwrap(editor.migrationPlan(factory: standard))
		editor.apply(plan, decision: .carryOver(replacing: [ShortcutKey(119)]))
		d.rejectedKey = "KeyArrayMode2"
		XCTAssertFalse(editor.commit(to: d))
		XCTAssertEqual(current() as NSDictionary, saved as NSDictionary)
		XCTAssertEqual(ShortcutMigration.previousKeyboard(d) as NSDictionary?, old as NSDictionary)
		d.rejectedKey = nil
		XCTAssertNil(ShortcutMigration.prepare(d, factory: standard))
		XCTAssertEqual(current() as NSDictionary, saved as NSDictionary)
		XCTAssertTrue(editor.commit(to: d))
		XCTAssertEqual(resolved(current(), ShortcutKey(119), .fitWidth), 30)
		XCTAssertEqual(resolved(current(), ShortcutKey(119), .fitScreen), 9)
	}


	func testExplicitChoicesRemainDistinctFromFollowingAnIdenticalStandard() throws {
		var personal = legacy("1.7.9")
		personal["KeyArray"]!.removeAll { ["c", "p"].contains($0["key"] as? String) }
		personal["KeyArray"]!.append(binding("c", 0, 54))
		load(personal)
		let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertTrue(choice.choose(.carryOver(replacing: []), in: settings))
		let assigned = Keymap.Slot(.base, ShortcutKey(99))
		let removed = Keymap.Slot(.base, ShortcutKey(112))
		let store = KeymapStore(settings)
		let saved = try XCTUnwrap(store.revision)
		XCTAssertTrue(saved.edits.isSuperset(of: [assigned, removed]))
		XCTAssertTrue(saved.active.edits(from: Keymap(factory)).isEmpty)

		// In a future update both the pinned C and explicitly removed P
		// must conflict. An untouched key follows the new standard directly.
		var future = factory
		future["KeyArray"] = [binding("c", 0, 10), binding("p", 0, 12), binding("b", 2, 54)]
		let next = try XCTUnwrap(Keymap.Merge(previous: Keymap(factory), personal: saved.active,
											  incoming: Keymap(future), explicit: saved.edits))
		XCTAssertEqual(next.conflicts.map(\.key), [assigned.key, removed.key])
		let carried = next.selection(for: .carryOver(replacing: []))
		XCTAssertEqual(carried.active.actions(in: .base)[assigned.key]?.action, 54)
		XCTAssertNil(carried.active.actions(in: .base)[removed.key])
		XCTAssertEqual(carried.active.actions(in: .base)[ShortcutKey(98, 2)]?.action, 54)
		let adopted = next.selection(for: .carryOver(replacing: [assigned.key, removed.key]))
		XCTAssertEqual(adopted.active, Keymap(future))
		XCTAssertTrue(adopted.edits.isEmpty)

		let editor = editorForSavedKeys(settings)
		XCTAssertNotNil(editor.append(binding("j", 4, 0), device: .keyboard, layer: 0))
		XCTAssertTrue(editor.commit(to: settings))
		let after = try XCTUnwrap(store.revision)
		XCTAssertTrue(after.edits.isSuperset(of: [assigned, removed, Keymap.Slot(.base, ShortcutKey(106, 4))]))
		let reset = editorForSavedKeys(settings)
		reset.reset(.keyboard, defaults: factory)
		XCTAssertTrue(reset.commit(to: settings))
		XCTAssertTrue(try XCTUnwrap(store.revision).edits.isEmpty)
		XCTAssertEqual(store.history?.original as NSDictionary?, personal as NSDictionary)
	}

	func testKeyboardEditsPreserveNewerRemoteRowsAndRejectStaleKeyboardDrafts() throws {
		var data = legacy("1.7.9")
		data["KeyArray"]!.insert(remote, at: 0)
		load(data)
		let first = editorForSavedKeys(settings), stale = editorForSavedKeys(settings)
		XCTAssertNotNil(first.append(binding("j", 4, 0), device: .keyboard, layer: 0))
		XCTAssertNotNil(stale.append(binding("k", 4, 0), device: .keyboard, layer: 0))
		let changed = binding("\u{8}", 100, 14, 23)
		data["KeyArray"]![0] = changed
		settings.set(data["KeyArray"], forKey: "KeyArray")
		XCTAssertTrue(first.commit(to: settings))
		XCTAssertEqual(current()["KeyArray"]?.first as NSDictionary?, changed as NSDictionary)
		XCTAssertFalse(stale.commit(to: settings))
		XCTAssertEqual(resolved(current(), ShortcutKey(106, 4), .fitScreen), 0)
		XCTAssertNil(resolved(current(), ShortcutKey(107, 4), .fitScreen))
	}

	func testMixedDeviceDraftIsRolledBackOnRejectedKeyboardOrMouseWrite() throws {
		let d = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		var data = legacy("1.7.9")
		data["KeyArray"]!.insert(remote, at: 1)
		data["MouseArray"] = [["button": 2, "modifier": 0, "action": 7]]
		load(data)
		let editor = InputBindingEditor()
		editor.begin(data)
		editor.loadHistory(d, factory: factory)
		XCTAssertNotNil(editor.append(binding("j", 4, 1), device: .keyboard, layer: 2))
		XCTAssertNotNil(editor.append(binding("\u{10}", 100, 3), device: .remote, layer: 0))
		XCTAssertNotNil(editor.append(["button": 3, "modifier": 2, "action": 6], device: .mouse, layer: 0))
		let before = try XCTUnwrap(d.persistentDomain(forName: suite))
		for blocked in ["MouseArray", "KeyArrayMode3", "KeyboardTransition18", ShortcutMigration.completed] {
			d.rejectedKey = blocked
			XCTAssertFalse(editor.commit(to: d), blocked)
			XCTAssertEqual(d.persistentDomain(forName: suite) as NSDictionary?, before as NSDictionary, blocked)
			XCTAssertFalse(KeymapStore(d).hasPendingWrite)
		}
		d.rejectedKey = nil
		XCTAssertTrue(editor.commit(to: d))
		XCTAssertEqual(d.array(forKey: "MouseArray")?.count, 2)
		XCTAssertEqual(current()["KeyArray"]?.filter { BindingDomain.key.device($0) == .remote }.count, 2)
		XCTAssertEqual(resolved(current(), ShortcutKey(106, 4), .dividedWidth), 1)
	}


	func testInterruptedWriteKeepsOnlyIndependentLaterEditsAndTheRestorePoint() throws {
		let old = legacy("1.7.9")
		load(old)
		let d = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		let offer = try XCTUnwrap(ShortcutMigration.prepare(d, factory: factory))
		d.rejectedKey = "KeyboardTransition18"
		XCTAssertFalse(offer.choose(.useDefaults, in: d))
		d.rejectedKey = nil
		// Simulate a quit between the two compatibility-table writes. A
		// separate client then changes a different table before relaunch.
		d.set(ShortcutMigration.keyboard(factory)["KeyArray"], forKey: "KeyArray")
		let edited = try XCTUnwrap(old["KeyArrayMode2"]) + [binding("j", 4, 1)]
		d.set(edited, forKey: "KeyArrayMode2")
		XCTAssertNil(ShortcutMigration.prepare(d, factory: factory))
		var expected = old
		expected["KeyArrayMode2"] = edited
		XCTAssertEqual(current() as NSDictionary, expected as NSDictionary)
		XCTAssertEqual(ShortcutMigration.activeBindings(d) as NSDictionary, expected as NSDictionary)
		XCTAssertEqual(ShortcutMigration.previousKeyboard(d) as NSDictionary?, old as NSDictionary)
		XCTAssertEqual(ShortcutMigration.history(d)?.usingPrevious, true)
		XCTAssertFalse(KeymapStore(d).hasPendingWrite)
	}

	func testPreviousJournalFormatRecoversAfterAnInterruptedUpdate() throws {
		let old = legacy("1.7.9")
		load(old)
		let target = ShortcutMigration.keyboard(factory)
		let history = Keymap.History(legacy: .hierarchy, original: old, usingPrevious: false)
		settings.set(["from": old, "to": target, "history": history.fields], forKey: "PendingKeyboardTransition18")
		settings.set(target["KeyArray"], forKey: "KeyArray")
		XCTAssertEqual(ShortcutMigration.activeBindings(settings) as NSDictionary, old as NSDictionary)
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(current() as NSDictionary, target as NSDictionary)
		XCTAssertFalse(KeymapStore(settings).hasPendingWrite)
		let editor = editorForSavedKeys(settings)
		editor.restoreKeyboard()
		XCTAssertTrue(editor.commit(to: settings))
		XCTAssertEqual(current() as NSDictionary, old as NSDictionary)
	}


	func testMissingCompatibilityTableCanBeRebuiltWithoutLosingACustomizationOrBlockingEditing() throws {
		var old = legacy("1.7.9")
		old["KeyArrayMode2"]!.append(binding("j", 4, 0))
		load(old)
		let offer = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertTrue(offer.choose(.carryOver(replacing: []), in: settings))
		let installed = current()
		settings.removeObject(forKey: "KeyArrayMode2")
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertEqual(settings.array(forKey: "KeyArrayMode2") as NSArray?, installed["KeyArrayMode2"] as NSArray?)
		let editor = InputBindingEditor()
		editor.begin(ShortcutMigration.activeBindings(settings))
		editor.loadHistory(settings, factory: factory)
		XCTAssertNotNil(editor.append(binding("p", 4, 1), device: .keyboard, layer: 0))
		XCTAssertTrue(editor.commit(to: settings))
		XCTAssertEqual(resolved(current(), ShortcutKey(106, 4), .fitWidth), 0)
		XCTAssertEqual(resolved(current(), ShortcutKey(112, 4), .actualSize), 1)
		XCTAssertEqual(ShortcutMigration.previousKeyboard(settings) as NSDictionary?, old as NSDictionary)
	}

	func testUnknownRecordDoesNotGetReplacedByAnOrdinaryEdit() throws {
		load(legacy("1.7.9"))
		let choice = try XCTUnwrap(ShortcutMigration.prepare(settings, factory: factory))
		XCTAssertTrue(choice.choose(.useDefaults, in: settings))
		var future = try XCTUnwrap(settings.dictionary(forKey: "KeyboardTransition18"))
		future["schema"] = 999
		settings.set(future, forKey: "KeyboardTransition18")
		let before = try XCTUnwrap(settings.persistentDomain(forName: suite))
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
		let editor = editorForSavedKeys(settings)
		XCTAssertNotNil(editor.append(binding("j", 4, 0), device: .keyboard, layer: 0))
		XCTAssertFalse(editor.commit(to: settings))
		XCTAssertEqual(settings.persistentDomain(forName: suite) as NSDictionary?, before as NSDictionary)
	}

	func testInvalidBackupDoesNotOfferRestoreOrAnAnnouncement() {
		var fields = legacy("1.7.9")
		fields["KeyArrayMode2"]![0]["key"] = "q"
		settings.set(fields, forKey: ShortcutMigration.backup)
		settings.set(true, forKey: ShortcutMigration.completed)
		settings.set(true, forKey: ShortcutMigration.pending)
		XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
		XCTAssertNil(ShortcutMigration.prepare(settings, factory: factory))
	}
}
