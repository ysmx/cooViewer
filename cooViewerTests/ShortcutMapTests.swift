import XCTest

@MainActor final class ShortcutMapTests: XCTestCase {
	private let physical: [UInt16] = [119, 97, 115, 100]
	private func key(_ key: String, _ action: Int, _ flags: Int = 0, step: Int? = nil, reverse: Bool = false) -> BindingFields {
		var result: BindingFields = ["key": key, "action": action, "modifier": flags, "switchAction": reverse]
		result["value"] = step
		return result
	}

	private var arrays: BindingArrays {
		let vertical = [key("w", 30, step: 20), key("\u{f700}", 30, step: 20),
						key("s", 31, step: 20), key("\u{f701}", 31, step: 20), key(" ", 27)]
		let horizontal = [key("a", 32, step: 20), key("\u{f702}", 32, step: 20),
						  key("d", 33, step: 20), key("\u{f703}", 33, step: 20)]
		return [
			"KeyArray": [key("a", 0, reverse: true), key("d", 1, reverse: true), key(" ", 0), key("z", 0, reverse: true),
						 key("\u{f702}", 0, reverse: true), key("\u{f703}", 1, reverse: true),
						 key("w", 9), key("s", 8), key("\u{f700}", 9), key("\u{f701}", 8), key("\r", 21),
						 key("\u{3}", 21, 8), key("l", 34), key("t", 18), key("k", 10, 100), key("2", 39, step: 20)],
			"KeyArrayMode2": vertical, "KeyArrayMode3": vertical + horizontal
		]
	}

	private func map(_ context: ShortcutContext, _ bindings: BindingArrays? = nil) -> ShortcutMap {
		ShortcutMap(arrays: bindings ?? arrays, context: context, catalog: InputCatalog(menu: NSMenu(), domain: .key), physical: physical)
	}

	private func contextWithPositions(_ rows: [String]) -> ShortcutContext {
		let c = ShortcutContext()
		for row in rows {
			c.beginPositionRow()
			for (index, key) in row.utf16.enumerated() {
				c.addPosition(code: UInt16(index), character: key == 32 ? 0 : key, visible: true)
			}
		}
		return c
	}

	func testGuideUsesTheActiveModeAndDirectionWithoutMirroringScrolling() {
		let context = ShortcutContext()
		for (mode, expected) in [[9, 0, 8, 1], [30, 0, 31, 1], [30, 32, 31, 33], [30, 32, 31, 33]].enumerated() {
			context.mode = Int32(mode)
			for left in [false, true] {
				context.readFromLeft = left
				let model = map(context)
				XCTAssertEqual(model.pairs.map { Int($0.match.action) }, expected.map { left && $0 < 2 ? 1 - $0 : $0 })
				let rows = model.sections.flatMap(\.rows)
				XCTAssertEqual(rows.first(where: { $0.keys.contains("Z") })?.action, left ? 1 : 0)
				XCTAssertEqual(rows.first(where: { $0.keys.contains("Space") })?.action, mode == 0 ? 0 : 27)
				XCTAssertFalse(rows.flatMap(\.keys).contains("K"))
			}
		}
	}

	func testAShadowedOrDifferentActionAndAmountCannotBeShownAsAnEquivalentPair() {
		var edited = arrays
		edited["KeyArrayMode2"]!.insert(key("a", 999), at: 0)
		edited["KeyArrayMode2"]!.insert(key("s", 31, step: 50), at: 0)
		edited["KeyArrayMode2"]!.insert(key("d", 1), at: 0)
		let c = ShortcutContext()
		c.mode = 1
		let model = map(c, edited)
		XCTAssertEqual(model.pairs.map(\.index), [0])
		XCTAssertFalse(model.sections.flatMap(\.rows).flatMap(\.keys).contains("A"))
		let qwertz = ShortcutPair.pairs(physical: [122, 113, 115, 100]) { code in
			guard let binding = ViewerActionResolver.resolveKeyAction(character: code.code, modifier: 0,
																	 bindings: self.arrays["KeyArray"]!, readFromLeft: false) else { return nil }
			return ShortcutMatch(fields: binding.binding, action: binding.action)
		}
		XCTAssertEqual(qwertz.map(\.index), [2, 3])
	}

	func testViewModesGroupKeepsTheDirectChoicesBesideTheCycleKey() throws {
		let c = ShortcutContext()
		c.splitTitle = "Split Image"
		var data = arrays
		data["KeyArray"]! += [key("y", 42), key("u", 51), key("i", 52), key("p", 12)]
		let sections = map(c, data).sections
		let modes = try XCTUnwrap(sections.firstIndex { $0.name == "DisplayMode" })
		XCTAssertEqual(sections[modes].rows.map(\.keys), [["Y"], ["⌘1"], ["⌘2"], ["⌘3"], ["⌘4"], ["U"], ["I"]])
		XCTAssertEqual(sections[modes].rows.first { $0.keys == ["⌘4"] }?.title, c.splitTitle)
		let display = try XCTUnwrap(sections.firstIndex { $0.name == "Display" })
		XCTAssertEqual(display, modes + 1)
		XCTAssertEqual(sections[display].rows.map(\.keys), [["T"], ["P"]])
		let direct = try XCTUnwrap(map(c).sections.first { $0.name == "DisplayMode" })
		XCTAssertEqual(direct.rows.flatMap(\.keys), ["⌘1", "⌘2", "⌘3", "⌘4"])
		c.shelf = true
		c.unavailable = IndexSet([42, 51, 52])
		XCTAssertFalse(map(c, data).sections.contains { $0.name == "DisplayMode" })
	}

	func testShelfAndGridReserveOnlyVisiblePositionsAndOverrideNumberEntry() {
		var c = contextWithPositions(["jkl"])
		c.shelf = true
		c.opensSelection = true
		let rows = map(c).sections.flatMap(\.rows)
		XCTAssertEqual(rows.filter { $0.keys.contains("L") }.count, 1)
		XCTAssertNil(rows.first { $0.action == 34 })
		XCTAssertTrue(rows.contains { $0.action == 57 && $0.keys.contains("↩") && $0.keys.contains("⌅") })
		XCTAssertFalse(rows.contains { $0.action == 21 || $0.keys.contains("⌘1") })
		c = contextWithPositions(["jk "])
		c.shelf = true
		XCTAssertTrue(map(c).sections.flatMap(\.rows).contains { $0.action == 34 && $0.keys == ["L"] })
		c.addPosition(code: 37, character: 108, visible: false)
		XCTAssertFalse(map(c).sections.flatMap(\.rows).contains { $0.keys.contains("L") })
		c = contextWithPositions(["u o", "jkl"])
		c.opensSelection = true
		c.shelf = true
		c.grid = true
		c.mode = 3
		c.gridActions = IndexSet([0, 1, 8, 9, 18, 57, 58])
		let grid = map(c)
		XCTAssertEqual(grid.pairs.map(\.match.action), [9, 0, 8, 1])
		let gridRows = grid.sections.flatMap(\.rows)
		XCTAssertEqual(gridRows.first { !$0.positionRows.isEmpty }?.positionRows, c.positions)
		XCTAssertTrue(gridRows.contains { $0.action == 18 && $0.keys.contains("T") && $0.keys.contains("⌘W") })
		XCTAssertFalse(gridRows.contains { $0.action == 39 || $0.action == 34 || $0.action == 21 })
	}

	func testOnlyActiveLayerAndPhysicalPositionsCanReserveTheGuideKey() {
		var bindings = arrays
		bindings["KeyArrayMode2"]!.append(key("?", 0, 1))
		let c = ShortcutContext()
		XCTAssertTrue(map(c, bindings).hasQuestionShortcut)
		c.mode = 1
		XCTAssertFalse(map(c, bindings).hasQuestionShortcut)
		c.grid = true
		XCTAssertTrue(map(c, bindings).hasQuestionShortcut)
		let grid = contextWithPositions(["?k"])
		grid.grid = true
		XCTAssertFalse(map(grid, bindings).hasQuestionShortcut)
		c.grid = false
		c.original = true
		XCTAssertTrue(map(c, bindings).hasQuestionShortcut)
		bindings["KeyArrayMode3"]!.append(key("?", 31, 1, step: 20))
		XCTAssertFalse(map(c, bindings).hasQuestionShortcut)
	}

	func testThumbnailCloseAliasesAndUndoDoNotDuplicateCommands() {
		var bindings = arrays
		bindings["KeyArray"]! += [key("h", 46), key("z", 0, 16), key("Z", 1, 17)]
		let c = ShortcutContext()
		c.grid = true
		c.gridActions = IndexSet([0, 1, 18, 46])
		c.aliases = [46: 18]
		let rows = map(c, bindings).sections.flatMap(\.rows)
		XCTAssertEqual(rows.first { $0.action == 18 }?.keys, ["T", "H", "⌘W"])
		XCTAssertFalse(rows.contains { $0.action == 46 })
		c.grid = false
		c.undoTitle = "Undo"
		c.redoTitle = "Redo"
		let main = map(c, bindings).sections.flatMap(\.rows)
		XCTAssertEqual(main.filter { $0.keys.contains("⌘Z") }.map(\.title), ["Undo"])
		XCTAssertEqual(main.filter { $0.keys.contains("⇧⌘Z") }.map(\.title), ["Redo"])
	}

	func testOriginalSizeForcesItsOwnScrollKeysAndKeepsStandalonePageKeys() {
		let c = ShortcutContext()
		c.original = true
		let model = map(c)
		XCTAssertEqual(model.pairs.map(\.match.action), [30, 32, 31, 33])
		let rows = model.sections.flatMap(\.rows)
		XCTAssertTrue(rows.contains { $0.action == 0 && $0.keys == ["Z"] })
		XCTAssertTrue(rows.contains { $0.action == 27 && $0.keys == ["Space"] })
		XCTAssertTrue(rows.contains { $0.action == 46 && $0.keys == ["⌘W"] })
		XCTAssertFalse(rows.contains { $0.action == 18 || $0.action == 21 || $0.keys.contains("⌘1") })
	}

	func testOriginalWindowKeepsCustomPageAndCloseKeysWhileTheReaderUsesItsOverrides() {
		var bindings = arrays
		bindings["KeyArray"]! += [key("u", 1), key("i", 46)]
		bindings["KeyArrayMode3"]! += ["z", "u", "i", "j"].map { key($0, 31, step: 27) }
		let c = ShortcutContext()
		c.mode = 2
		func actions() -> [String: Int32] {
			let active = ShortcutMap.bindings(bindings, context: c)
			let matches = ShortcutMap.resolved(active, context: c)
			return Dictionary(uniqueKeysWithValues: matches.map { ($0.0.label, $0.1.action) })
		}
		let reader = actions()
		for key in ["Z", "U", "I", "J"] { XCTAssertEqual(reader[key], 31) }
		c.original = true
		let panel = actions()
		XCTAssertEqual(panel["Z"], 0)
		XCTAssertEqual(panel["U"], 1)
		XCTAssertEqual(panel["I"], 46)
		XCTAssertEqual(panel["J"], 31)
		bindings["KeyArray"]!.insert(key("a", 1, reverse: true), at: 0)
		XCTAssertEqual(actions()["A"], 1)
		XCTAssertEqual(actions()["D"], 33)
	}


	func testKeymapEditorReaderMenuAndGuideAgreeAcrossAllModes() throws {
		var data = arrays
		data["KeyArray"]! += [key("\u{1b}", 6), key("\u{8}", 6), key("o", 6, 16), key("b", 6),
							  key("v", 11), key("n", 6, 4), key("j", 6, 4)]
		data["KeyArrayMode2"]! += [key("b", 999), key("b", 6), key("j", 7, 4)]
		data["KeyArrayMode3"]! += [key("b", 7, reverse: true), key("v", 6, reverse: true)]
		let profile = InputProfile(data)
		for mode in ViewerMode.allCases {
			let context = ShortcutContext()
			context.mode = mode.rawValue
			let rows = ShortcutMap.bindings(data, context: context)
			let layer = BindingLayer.resolve(for: .keyboard, viewerMode: mode)
			for left in [false, true] {
				context.readFromLeft = left
				let guide = Dictionary(uniqueKeysWithValues: ShortcutMap.resolved(rows, context: context))
				if !left { XCTAssertEqual(Keymap(data).actions(in: layer), guide) }
				for key in Set(rows.compactMap(ShortcutKey.init(binding:))) {
					let reader = ViewerActionResolver.resolveKeyAction(character: key.code, modifier: key.modifiers,
																	  bindings: rows, readFromLeft: left)
					let query = BindingLookup(domain: .key, code: Int32(key.code), modifier: key.modifiers)
					let editor = profile.resolve(query, kind: .keyboard, mode: mode, readFromLeft: left)
					if case .matchedExecutable(_, let action) = editor {
						XCTAssertEqual(reader?.action, action)
						XCTAssertEqual(guide[key]?.action, action)
					} else {
						XCTAssertNotEqual(reader?.executable, true)
						XCTAssertNil(guide[key])
					}
				}
				for action in Set(guide.values.map(\.action)) {
					let menu = try XCTUnwrap(ViewerActionResolver.menuBinding(action: action, bindings: rows, readFromLeft: left))
					let key = try XCTUnwrap(ShortcutKey(binding: menu))
					XCTAssertEqual(guide[key]?.action, action)
				}
			}
		}
	}

	func testSurfaceSpecificKeysDoNotLeakIntoOtherMenusOrSettings() {
		let rows = [key("\u{8}", 0), key("\u{1b}", 0), key("3", 0), key("i", 0)]
		XCTAssertNil(ViewerActionResolver.resolveKeyAction(character: 8, modifier: 0, bindings: rows, readFromLeft: false))
		XCTAssertEqual(ViewerActionResolver.resolveKeyAction(character: 8, modifier: 0, bindings: rows, readFromLeft: false,
															 surface: .fullImagePanel)?.action, 0)
		XCTAssertNil(ViewerActionResolver.resolveKeyAction(character: 51, modifier: 0, bindings: rows, readFromLeft: false,
														   surface: .thumbnail))
		for grid in [false, true] {
			let menu = ViewerActionResolver.menuBinding(action: 0, bindings: rows, readFromLeft: false, grid: grid)
			XCTAssertEqual(menu?["key"] as? String, grid ? "i" : "3")
		}
	}

	func testMenuGuideAndCustomBindingsAgreeOnReservedKeysAndGridDigits() {
		let c = ShortcutContext()
		let bindings = [key("o", 4, 16), key("F", 4, 17), key("z", 4, 16), key("1", 4), key("1", 4, 2)]
		func check(_ expected: [String], _ modifier: Int) {
			let matches = ShortcutMap.resolved(bindings, context: c)
			XCTAssertEqual(matches.map(\.0.label), expected)
			let first = ViewerActionResolver.menuBinding(action: 4, bindings: bindings, readFromLeft: false,
				canUndo: c.undoTitle != nil, grid: c.grid)
			XCTAssertEqual(first?["modifier"] as? Int, modifier)
			XCTAssertEqual(first?["key"] as? String, modifier == 16 ? "z" : "1")
		}
		check(["⌘Z", "1", "⌥1"], 16)
		c.undoTitle = "Undo"
		check(["1", "⌥1"], 0)
		c.grid = true
		c.gridActions = IndexSet([4])
		check(["⌥1"], 2)
		XCTAssertNil(ViewerActionResolver.resolveKeyAction(character: 111, modifier: 16, bindings: bindings, readFromLeft: false))
	}

	func testDiscardingAnExtraShortcutKeepsTheRemainingKeyInTheComparison() throws {
		let old = [key("t", 18), key("v", 18)]
		let standard = [key("t", 18), key("v", 42)]
		let catalog = InputCatalog(menu: NSMenu(), domain: .key)
		let comparison = ShortcutChanges(previous: ["KeyArray": old], standard: ["KeyArray": standard], catalog: catalog, choices: [])
		let thumbnails = try XCTUnwrap(comparison.rows.first { $0.title == catalog.displayName(18) })
		XCTAssertTrue(thumbnails.previous.contains("V"))
		XCTAssertTrue(thumbnails.previous.contains("T"))
		XCTAssertEqual(thumbnails.standard, "T")
	}


	func testKeepingACommonCustomizationDoesNotCreateAnExtraRowForAnUnrelatedDefault() {
		let old = [key("n", 0, 4), key("z", 0)]
		let next = old + [key("a", 0)]
		let catalog = InputCatalog(menu: NSMenu(), domain: .key)
		let comparison = ShortcutChanges(previous: ["KeyArray": old], standard: ["KeyArray": next], catalog: catalog,
										 choices: [], customizations: [Keymap.Slot(.base, ShortcutKey(110, 4))])
		XCTAssertTrue(comparison.rows.isEmpty)
		let without = ShortcutChanges(previous: ["KeyArray": old], standard: ["KeyArray": [key("a", 0), key("z", 0)]],
									  catalog: catalog, choices: [], customizations: [Keymap.Slot(.base, ShortcutKey(110, 4))])
		XCTAssertEqual(without.rows.first?.previous, "⌃N")
	}

	func testComparisonIncludesAllModesInheritingAChangedDistance() throws {
		let catalog = InputCatalog(menu: NSMenu(), domain: .key)
		var old: BindingArrays = ["KeyArray": [key("j", 13, 4, step: 9)]]
		var next: BindingArrays = ["KeyArray": [key("j", 13, 4, step: 10)]]
		func detail() throws -> String {
			let comparison = ShortcutChanges(previous: old, standard: next, catalog: catalog, choices: [],
											 customizations: [Keymap.Slot(.base, ShortcutKey(106, 4))])
			XCTAssertEqual(comparison.rows.count, 1)
			return try XCTUnwrap(comparison.rows.first?.title)
		}
		XCTAssertEqual(try detail(), "⌃J   " + inputString("AllModes"))
		old["KeyArrayMode3"] = [key("j", 13, 4, step: 19)]
		next["KeyArrayMode3"] = old["KeyArrayMode3"]
		let names = ["Fit to Screen", "Fit to Screen Width"].map { NSLocalizedString($0, comment: "") }
		XCTAssertEqual(try detail(), "⌃J   " + names.joined(separator: " / "))
	}

	func testComparisonAlwaysShowsBothHalvesOfABookmarkPair() throws {
		let old = [key("c", 6), key("B", 7, 1)]
		let standard = [key("b", 6), key("B", 7, 1)]
		let comparison = ShortcutChanges(previous: ["KeyArray": old], standard: ["KeyArray": standard],
										 catalog: InputCatalog(menu: NSMenu(), domain: .key), choices: [])
		let pair = try XCTUnwrap(comparison.rows.first { $0.title == inputString("ChangeMarks") })
		XCTAssertEqual(pair.previous, "C / ⇧B")
		XCTAssertEqual(pair.standard, "B / ⇧B")
	}

	func testChangeNoticeBelongsOnlyToTheReleaseSeriesWithNewDefaults() throws {
		let title = String(format: inputString("Changes"), "1.8")
		for version in ["1.8", "1.8.0", "1.8.12", "1.8.0b16"] {
			let notice = try XCTUnwrap(ShortcutChangeNotice(version: version))
			XCTAssertEqual(notice.title, title)
		}
		for version in [nil, "", "1", "1..8", "1.8.", "1.8.x", "1.7.9", "1.80", "11.8.0", "1.9", "1.9.0", "2.0.0"] {
			XCTAssertNil(ShortcutChangeNotice(version: version), version ?? "nil")
		}
	}

	func testGuideUsesTheSameVersionedTitleForTheButtonAndTheComparison() throws {
		let guide = ShortcutGuide(frame: .zero, version: "1.8.0b16")
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 700, height: 480))
		guide.configure(NSMenu(), arrays: arrays, previous: nil, standard: arrays)
		guide.present(in: host, context: ShortcutContext(), changes: false)
		defer { guide.dismiss() }
		let change = try XCTUnwrap(guide.subviews.first { $0.identifier?.rawValue == "guide.changes" } as? NSButton)
		let title = String(format: inputString("Changes"), "1.8")
		XCTAssertTrue(change.title.hasPrefix(title))
		XCTAssertEqual(change.accessibilityLabel(), title)
		change.performClick(nil)
		XCTAssertTrue(guide.showingChanges)
		XCTAssertTrue(guide.subviews.contains { ($0 as? NSTextField)?.stringValue == title && !$0.isHidden })
		let list = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSScrollView }.first?.documentView)
		XCTAssertTrue(list.subviews.contains { ($0 as? NSTextField)?.stringValue == "1.7.9" })
		guide.configure(NSMenu(), arrays: arrays, previous: arrays, standard: arrays)
		XCTAssertFalse(list.subviews.contains { ($0 as? NSTextField)?.stringValue == "1.7.9" })
		XCTAssertTrue(list.subviews.contains { ($0 as? NSTextField)?.stringValue == inputString("PreviousLayout") })
		change.performClick(nil)
		XCTAssertFalse(guide.showingChanges)
	}

	func testUnannouncedReleaseGivesTheListMoreRoomEvenWithSavedCustomizations() throws {
		for windowed in [false, true] {
			var heights = [CGFloat]()
			for version in ["1.8.0", "1.9.0"] {
				let guide = ShortcutGuide(frame: .zero, version: version)
				let previous: BindingArrays = ["KeyArray": [key("n", 0, 4)]]
				guide.configure(NSMenu(), arrays: arrays, previous: previous, standard: arrays)
				let size = NSSize(width: 540, height: 320)
				let reference = windowed ? ShortcutReferenceWindow(guide: guide) : nil
				reference?.setContentSize(size)
				let host = reference?.contentView ?? NSView(frame: NSRect(origin: .zero, size: size))
				let context = ShortcutContext()
				context.preview = windowed
				guide.present(in: host, context: context, changes: false)
				defer { guide.dismiss() }
				let scroll = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSScrollView }.first)
				heights.append(scroll.frame.height)
				guard version == "1.9.0" else { continue }
				XCTAssertFalse(guide.subviews.contains { $0.identifier?.rawValue == "guide.changes" })
				guide.present(in: host, context: context, changes: true)
				XCTAssertFalse(guide.showingChanges)
				XCTAssertTrue(scroll.documentView?.subviews.contains { $0.identifier?.rawValue == "guide.action.18" } == true)
				let hint = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("?") })
				XCTAssertFalse(hint.isHidden)
				XCTAssertTrue(guide.bounds.contains(hint.frame))
				XCTAssertFalse(hint.frame.intersects(scroll.frame))
				if windowed {
					let modes = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSSegmentedControl }.first)
					XCTAssertFalse(modes.isHidden)
				}
			}
			XCTAssertGreaterThan(heights[1], heights[0])
		}
	}

	func testChangesCompareOldBindingsWithFactoryKeysEvenAfterEditing() throws {
		let old = [key("c", 6), key("d", 7), key("\u{f701}", 6), key("\u{f700}", 7),
				   key("d", 9, 4), key("\u{f700}", 9, 4), key("c", 6), key("a", 10)]
		let standard = [key("c", 53, 2), key("c", 54), key("b", 6), key("B", 7, 1), key("b", 10, 2),
						key("w", 9), key("\u{f700}", 9), key("x", 54, 100)]
		let comparison = ShortcutChanges(previous: ["KeyArray": old], standard: ["KeyArray": standard], catalog: InputCatalog(menu: NSMenu(), domain: .key))
		XCTAssertEqual(comparison.rows.first { $0.standard == "⌥C" }?.previous, "—")
		XCTAssertEqual(comparison.rows.first { $0.standard == "C" }?.previous, "—")
		let guide = ShortcutGuide(frame: .zero, version: "1.8.0")
		guide.configure(NSMenu(), arrays: ["KeyArray": [key("j", 54)]], previous: ["KeyArray": old], standard: ["KeyArray": standard])
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
		guide.present(in: host, context: ShortcutContext(), changes: true)
		let list = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSScrollView }.first?.documentView)
		for width in [900, 340, 200, 900] {
			host.setFrameSize(NSSize(width: width, height: 540))
			let fields = list.subviews.compactMap { $0 as? NSTextField }
			let labels = fields.map(\.stringValue)
			XCTAssertTrue(labels.contains(inputString("PreviousLayout")))
			XCTAssertFalse(labels.contains("1.7.9"))
			XCTAssertFalse(labels.contains("J"))
			XCTAssertTrue(labels.contains("C / D\n↓ / ↑"))
			XCTAssertTrue(labels.contains("B / ⇧B"))
			XCTAssertTrue(labels.contains("⌃D  ⌃↑"))
			XCTAssertEqual(fields.filter { $0.stringValue == "—" }.count, 2)
			for field in fields {
				XCTAssertTrue(list.bounds.contains(field.frame), "\(field.stringValue) at \(width)")
				XCTAssertFalse(fields.contains { $0 !== field && $0.frame.intersects(field.frame) })
			}
		}
		guide.dismiss()
	}

	func testGuideFeedbackAndHighlightedRowUseTheSameBinding() throws {
		let guide = ShortcutGuide(frame: .zero)
		defer { guide.dismiss() }
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
		let context = ShortcutContext()
		context.titles = [40: "Right", 41: "Left", 0: "Next"]
		let digits = (0...9).map { key(String($0), 39, step: $0 * 10) }
		func present(_ extra: [BindingFields] = []) {
			guide.configure(NSMenu(), arrays: ["KeyArray": digits + extra], previous: nil, standard: arrays)
			guide.present(in: host, context: context, changes: false)
		}
		present()
		let feedback = try XCTUnwrap(guide.subviews.first { $0.identifier?.rawValue == "guide.feedback" } as? NSTextField)
		let list = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSScrollView }.first?.documentView)
		func activeRows() -> [String] {
			list.subviews.compactMap { row -> String? in
				guard row.layer?.backgroundColor != nil else { return nil }
				return (row.subviews.first as? NSTextField)?.stringValue
			}
		}
		func check(_ text: String, _ flags: NSEvent.ModifierFlags, _ title: String?,
				   code: UInt16 = 0, file: StaticString = #filePath, line: UInt = #line) throws {
			let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
				timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
				isARepeat: false, keyCode: code))
			guide.highlight(event)
			let label = try XCTUnwrap(ShortcutKey(event: event)).label
			XCTAssertEqual(feedback.stringValue, title.map { label + "   " + $0 } ?? "", file: file, line: line)
			XCTAssertEqual(activeRows(), title.map { [$0] } ?? [], file: file, line: line)
		}
		try check("5", [], inputString("PercentDigits"))
		try check("5", .command, "Left")
		try check("6", .command, "Right")
		try check("9", .option, nil)
		try check("1", .command, InputCatalog.modeNames[0])
		try check("9", .numericPad, nil)
		present([key("9", 40, 2), key("9", 41, 8)])
		try check("9", .option, "Right")
		try check("9", .numericPad, "Left")
		try check("9", [], inputString("PercentDigits"))
		context.grid = true
		context.gridActions = IndexSet([0])
		present([key("8", 0, 8), key("7", 999, 8), key("6", 40, 8)])
		// Relayout must not replay the last key as an unrelated grid command.
		XCTAssertEqual(activeRows(), [])
		XCTAssertEqual(feedback.stringValue, "")
		try check("9", [], inputString("GridRange"))
		try check("9", .option, nil)
		try check("9", .numericPad, inputString("GridRange"))
		try check("8", .numericPad, "Next")
		try check("7", .numericPad, nil)
		try check("6", .numericPad, nil)
		context.grid = false
		context.enteringNumber = true
		present([key("9", 40, 2)])
		try check("9", .option, inputString("Digits"))
		try check("9", .numericPad, inputString("Digits"))
		try check("5", .command, "Left")
		try check("\u{8}", [], inputString("DeleteDigit"))
		context.enteringNumber = false
		context.redoTitle = "Redo"
		context.beginPositionRow()
		context.addPosition(code: 37, character: 108, visible: true)
		present([key("l", 0), key("x", 40), key("X", 41)])
		// Identical labels need not have the same character or physical key.
		try check("x", [], "Right")
		try check("X", [], "Left")
		present([key("X", 40)])
		XCTAssertEqual(activeRows(), [])
		XCTAssertEqual(feedback.stringValue, "")
		try check("l", [], inputString("Position"), code: 37)
		try check("l", [], nil, code: 38)
		try check("l", .option, nil, code: 37)
		try check("Z", [.command, .shift], "Redo")
		try check("f", .command, inputString("GuideFilterByName"))
		try check("F", [.command, .shift], inputString("GuideClearFilter"))
		try check("7", .command, inputString("GuideFilters"))
		present([key("q", 13, step: 3)])
		try check("q", [], String(format: inputString("ForwardBy"), "3"))
		present([key("q", 13, step: 8)])
		XCTAssertEqual(activeRows(), [])
		XCTAssertEqual(feedback.stringValue, "")
	}

	func testGuideFeedbackFollowsTheLastKeyAndClearsOnTimeoutOrDismissal() throws {
		let guide = ShortcutGuide(frame: .zero)
		guide.configure(NSMenu(), arrays: arrays, previous: nil, standard: arrays)
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
		guide.present(in: host, context: ShortcutContext(), changes: false)
		let feedback = try XCTUnwrap(guide.subviews.first { $0.identifier?.rawValue == "guide.feedback" } as? NSTextField)
		func press(_ key: String) throws {
			let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
				timestamp: 0, windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
				isARepeat: false, keyCode: 0))
			guide.highlight(event)
			XCTAssertTrue(feedback.stringValue.hasPrefix(key.uppercased() + "   "))
		}
		try press("z")
		try press("t")
		let cleared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "stringValue == ''"), object: feedback)
		wait(for: [cleared], timeout: 3)
		try press("z")
		guide.dismiss()
		XCTAssertEqual(feedback.stringValue, "")
	}

	func testOpenGuideFollowsTheActiveSurfaceAndFitsANarrowReader() throws {
		let guide = ShortcutGuide(frame: .zero)
		guide.configure(NSMenu(), arrays: arrays, previous: nil, standard: arrays)
		let reader = NSView(frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
		let grid = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 440))
		guide.present(in: reader, context: ShortcutContext(), changes: false)
		XCTAssertTrue(reader.bounds.contains(guide.frame))
		let list = try XCTUnwrap(guide.subviews.compactMap { $0 as? NSScrollView }.first?.documentView)
		XCTAssertTrue(list.subviews.contains { $0.identifier?.rawValue == "guide.action.21" })
		let c = contextWithPositions(["j l"])
		c.grid = true
		c.gridActions = IndexSet([0, 1, 8, 9, 18])
		guide.present(in: grid, context: c, changes: false)
		XCTAssertFalse(reader.subviews.contains(guide))
		XCTAssertTrue(grid.bounds.contains(guide.frame))
		XCTAssertFalse(list.subviews.contains { $0.identifier?.rawValue == "guide.action.21" })
		XCTAssertTrue(list.subviews.contains { $0.identifier?.rawValue == "guide.action.18" })
		grid.setFrameSize(NSSize(width: 200, height: 210))
		XCTAssertTrue(grid.bounds.contains(guide.frame), "\(guide.frame) inside \(grid.bounds)")
		XCTAssertEqual(guide.frame.width, 184)
		grid.setFrameSize(NSSize(width: 1200, height: 800))
		XCTAssertEqual(guide.frame.width, 638)
		guide.dismiss()
		XCTAssertNil(guide.superview)
	}
}
