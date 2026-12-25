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

	func testEachLegacyGenerationMigratesOnceAndCanBeRestored() throws {
		for version in ["1.3.9", "1.5.3", "1.6.0", "1.7.5", "1.7.6", "1.7.8", "1.7.9", "1.8.0b9", "1.8.0b16"] {
			let commandOnly = version == "1.8.0b16"
			var old = legacy(version, commandOnly: commandOnly)
			old["KeyArray"]!.append(binding("c", 0, 6))
			old["KeyArray"]!.reverse()
			var data = old
			for table in ShortcutMigration.tables { data[table]!.insert(remote, at: 1) }
			data["MouseArray"] = [["button": 2, "action": 7, "modifier": 0]]
			load(data, version: version, commandOnly: commandOnly)
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertTrue(ShortcutMigration.changesPending(settings), version)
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
			ShortcutMigration.dismissChanges(settings)
			let editor = InputBindingEditor()
			editor.begin(current)
			editor.reset(.keyboard, defaults: previous)
			editor.commit(to: settings)
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertFalse(ShortcutMigration.changesPending(settings))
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
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertTrue(settings.bool(forKey: ShortcutMigration.completed), "mask \(mask)")
			XCTAssertTrue(ShortcutMigration.changesPending(settings), "mask \(mask)")
			XCTAssertEqual(try XCTUnwrap(ShortcutMigration.previousKeyboard(settings)) as NSDictionary, old as NSDictionary)
			XCTAssertEqual(settings.array(forKey: "MouseArray")! as NSArray, partial["MouseArray"]! as NSArray)
			for table in ShortcutMigration.tables {
				var expected = target[table]!
				expected.insert(remote, at: 1)
				XCTAssertEqual(settings.array(forKey: table)! as NSArray, expected as NSArray, "\(table), mask \(mask)")
			}
			ShortcutMigration.dismissChanges(settings)
			let installed = settings.persistentDomain(forName: suite)!
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertEqual(settings.persistentDomain(forName: suite)! as NSDictionary, installed as NSDictionary)
		}
	}

	func testFailedWritesDoNotCompleteOrAnnounceAnUpdateAndCanBeRetried() throws {
		let defaults = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		let old = legacy("1.7.9")
		let target = factory.mapValues { $0.filter { BindingDomain.key.device($0) == .keyboard } }
		for key in [ShortcutMigration.backup] + ShortcutMigration.tables + [ShortcutMigration.pending, ShortcutMigration.completed] {
			load(old)
			defaults.rejectedKey = key
			ShortcutMigration.migrate(defaults, factory: factory)
			XCTAssertFalse(ShortcutMigration.isComplete(defaults), key)
			XCTAssertFalse(ShortcutMigration.changesPending(defaults), key)
			if key == ShortcutMigration.backup || ShortcutMigration.tables.contains(key) {
				for table in ShortcutMigration.tables {
					XCTAssertEqual(defaults.array(forKey: table)! as NSArray, old[table]! as NSArray, key)
				}
			}
			if key == ShortcutMigration.backup {
				XCTAssertNil(ShortcutMigration.previousKeyboard(defaults))
			} else {
				XCTAssertEqual(try XCTUnwrap(ShortcutMigration.previousKeyboard(defaults)) as NSDictionary, old as NSDictionary)
				// Earlier builds could already have advanced the app version.
				defaults.set("1.8.0", forKey: "Version")
			}
			defaults.rejectedKey = nil
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertTrue(ShortcutMigration.changesPending(settings), key)
			XCTAssertEqual(try XCTUnwrap(ShortcutMigration.previousKeyboard(settings)) as NSDictionary, old as NSDictionary)
			for table in ShortcutMigration.tables {
				XCTAssertEqual(settings.array(forKey: table)! as NSArray, target[table]! as NSArray, key)
			}
		}
	}

	func testRestoreWhileAwaitingRetryIsNotUndoneOnRelaunch() throws {
		let defaults = try XCTUnwrap(RejectingDefaults(suiteName: suite))
		let old = legacy("1.7.9")
		load(old)
		defaults.rejectedKey = ShortcutMigration.pending
		ShortcutMigration.migrate(defaults, factory: factory)
		XCTAssertFalse(ShortcutMigration.isComplete(defaults))
		let editor = InputBindingEditor()
		editor.begin(defaults.dictionaryWithValues(forKeys: ShortcutMigration.tables) as! BindingArrays)
		editor.reset(.keyboard, defaults: try XCTUnwrap(ShortcutMigration.previousKeyboard(defaults)))
		editor.commit(to: defaults)
		ShortcutMigration.migrate(settings, factory: factory)
		XCTAssertFalse(ShortcutMigration.changesPending(settings))
		for table in ShortcutMigration.tables {
			XCTAssertEqual(settings.array(forKey: table)! as NSArray, old[table]! as NSArray)
		}
	}

	func testResumeNeverOverwritesAnEditOrACompletedRestore() {
		let old = legacy("1.7.9")
		for table in ShortcutMigration.tables {
			var edited = old
			edited["KeyArray"] = factory["KeyArray"]
			edited[table]![0]["key"] = "j"
			load(edited)
			settings.set(old, forKey: ShortcutMigration.backup)
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertFalse(ShortcutMigration.changesPending(settings))
			for key in ShortcutMigration.tables {
				XCTAssertEqual(settings.array(forKey: key)! as NSArray, edited[key]! as NSArray)
			}
			XCTAssertEqual(settings.dictionary(forKey: ShortcutMigration.backup)! as NSDictionary, old as NSDictionary)
		}

		load(old)
		settings.set(old, forKey: ShortcutMigration.backup)
		settings.set(true, forKey: ShortcutMigration.completed)
		ShortcutMigration.migrate(settings, factory: factory)
		XCTAssertFalse(ShortcutMigration.changesPending(settings))
		for key in ShortcutMigration.tables {
			XCTAssertEqual(settings.array(forKey: key)! as NSArray, old[key]! as NSArray)
		}
	}

	func testAnyCustomOrUnrecognizableBindingProtectsAllThreeTables() {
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
				ShortcutMigration.migrate(settings, factory: factory)
				XCTAssertFalse(ShortcutMigration.changesPending(settings))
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
			ShortcutMigration.migrate(settings, factory: factory)
			XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
		}
		load(legacy("1.7.9", commandOnly: true))
		ShortcutMigration.migrate(settings, factory: factory)
		XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
	}

	func testMouseAndRemoteEditsLeaveTheFirstReaderAnnouncementPending() {
		load(legacy("1.7.9"))
		ShortcutMigration.migrate(settings, factory: factory)
		let editor = InputBindingEditor()
		editor.begin(settings.dictionaryWithValues(forKeys: ShortcutMigration.tables) as! BindingArrays)
		XCTAssertNotNil(editor.append(remote, device: .remote, layer: 0))
		XCTAssertNotNil(editor.append(["button": 2, "modifier": 0, "action": 8], device: .mouse, layer: 0))
		editor.commit(to: settings)
		XCTAssertTrue(ShortcutMigration.changesPending(settings))
	}

	func testInvalidBackupDoesNotOfferRestoreOrAnAnnouncement() {
		var fields = legacy("1.7.9")
		fields["KeyArrayMode2"]![0]["key"] = "q"
		settings.set(fields, forKey: ShortcutMigration.backup)
		settings.set(true, forKey: ShortcutMigration.completed)
		settings.set(true, forKey: ShortcutMigration.pending)
		XCTAssertNil(ShortcutMigration.previousKeyboard(settings))
		XCTAssertFalse(ShortcutMigration.changesPending(settings))
	}
}
