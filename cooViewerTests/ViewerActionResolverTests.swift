//
//  ViewerActionResolverTests.swift
//  cooViewerTests
//

import XCTest

final class ViewerActionResolverTests: XCTestCase {

	private func keyBinding(key: String, modifier: Int32 = 0, action: Int32, switchAction: Bool = false, value: Int32? = nil) -> [String: Any] {
		var binding: [String: Any] = ["key": key, "modifier": NSNumber(value: modifier), "action": NSNumber(value: action), "switchAction": NSNumber(value: switchAction)]
		if let value {
			binding["value"] = NSNumber(value: value)
		}
		return binding
	}

	private func mouseBinding(button: Int32, modifier: Int32 = 0, action: Int32, switchAction: Bool = false) -> [String: Any] {
		["button": NSNumber(value: button), "modifier": NSNumber(value: modifier), "action": NSNumber(value: action), "switchAction": NSNumber(value: switchAction)]
	}

	// MARK: - Key resolution

	func testEverySavedMouseActionMapsToTheSameViewerCommandOnBothSides() {
		let forward: [Int32] = [
			 0,  2,  4,  6,  8, 13,  0,  1,  2,  3,
			 4,  5,  6,  7,  8,  9, 10, 11, 12, 13,
			14, 15, 16, 17, 18, 19, 20, -1, 22, 23,
			-1, 24, 25, 26, 27, 28, 29, 30, 31, 32,
			33, -1, 27, 34, 35, 36, 35, 37, 38, 40,
			41, 42, 43, 44, -1, 41, 45, 46, 47, -1,
			48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58
		]
		let back: [Int: Int32] = [0: 1, 1: 3, 2: 5, 3: 7, 4: 9, 5: 14, 42: 26, 46: 36, 55: 40]
		for (number, action) in forward.enumerated() {
			XCTAssertEqual(ViewerActionResolver.viewerAction(mouse: Int32(number), forward: true), action, "mouse \(number)")
			XCTAssertEqual(ViewerActionResolver.viewerAction(mouse: Int32(number), forward: false), back[number] ?? action, "mouse \(number)")
		}
		for unknown: Int32 in [-1, 71, .max] {
			XCTAssertEqual(ViewerActionResolver.viewerAction(mouse: unknown, forward: true), -1)
		}
	}

	func testNavigationMenuPrefersSpaceAndFollowsModeOverrides() {
		let base = [keyBinding(key: "z", action: 0), keyBinding(key: " ", action: 0)]
		XCTAssertEqual(ViewerActionResolver.menuBinding(action: 0, bindings: base, readFromLeft: false)?["key"] as? String, " ")
		let scroll = [keyBinding(key: " ", action: 27)] + base
		XCTAssertEqual(ViewerActionResolver.menuBinding(action: 0, bindings: scroll, readFromLeft: false)?["key"] as? String, "z")
	}

	func testOnePageShortcutsPreferShiftArrowsAndRespectModeOverrides() {
		let left = "\u{F702}", right = "\u{F703}"
		let base = [
			keyBinding(key: "Z", modifier: 1, action: 2, switchAction: true),
			keyBinding(key: "X", modifier: 1, action: 3, switchAction: true),
			keyBinding(key: left, modifier: 1, action: 2, switchAction: true),
			keyBinding(key: right, modifier: 1, action: 3, switchAction: true)
		]
		for fromLeft in [false, true] {
			for action: Int32 in [2, 3] {
				let useLeft = (action == 2) != fromLeft
				let arrow = useLeft ? left : right
				let binding = ViewerActionResolver.menuBinding(action: action, bindings: base, readFromLeft: fromLeft)
				XCTAssertEqual(binding?["key"] as? String, arrow)
				let overridden = [keyBinding(key: arrow, modifier: 1, action: 27)] + base
				let fallback = ViewerActionResolver.menuBinding(action: action, bindings: overridden, readFromLeft: fromLeft)
				XCTAssertEqual(fallback?["key"] as? String, useLeft ? "Z" : "X")
			}
		}
	}

	func testFirstPageShortcutMirrorsWithReadingDirection() {
		let bindings = [
			keyBinding(key: "x", modifier: 2, action: 5, switchAction: true),
			keyBinding(key: "\u{F702}", modifier: 2, action: 4, switchAction: true),
			keyBinding(key: "\u{F703}", modifier: 2, action: 5, switchAction: true)
		]
		XCTAssertEqual(ViewerActionResolver.menuBinding(action: 5, bindings: bindings, readFromLeft: false)?["key"] as? String, "\u{F703}")
		XCTAssertEqual(ViewerActionResolver.menuBinding(action: 5, bindings: bindings, readFromLeft: true)?["key"] as? String, "\u{F702}")
	}

	func testNoBindingsReturnsNil() {
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("z").value), modifier: 0, bindings: [], readFromLeft: false)
		XCTAssertNil(resolution)
	}

	func testMatchingKeyAndModifierReturnsBoundAction() {
		let bindings = [keyBinding(key: "n", action: 39)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertEqual(resolution?.action, 39)
	}

	func testResolutionCarriesTheMatchedBindingForExtraFieldsLikeValue() {
		// Some action bodies (skip/backskip/scroll/loupe-zoom) read a "value"
		// amount out of the matched binding directly, not just the action code.
		let bindings = [keyBinding(key: "n", action: 39, value: 10)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertEqual((resolution?.binding["value"] as? NSNumber)?.int32Value, 10)
	}

	func testMismatchedCharacterFallsThroughToNil() {
		let bindings = [keyBinding(key: "n", action: 39)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("x").value), modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertNil(resolution)
	}

	func testMismatchedModifierFallsThroughToNil() {
		let bindings = [keyBinding(key: "n", modifier: 0, action: 39)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 1, bindings: bindings, readFromLeft: false)
		XCTAssertNil(resolution)
	}

	func testFirstMatchingBindingWinsOverLaterOnes() {
		let bindings = [keyBinding(key: "n", action: 1), keyBinding(key: "n", action: 2)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertEqual(resolution?.action, 1)
	}

	func testSwitchActionMirrorsWhenReadingFromLeft() {
		let bindings = [keyBinding(key: "n", action: 0, switchAction: true)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: true)
		XCTAssertEqual(resolution?.action, 1)
	}

	func testSwitchActionDoesNotMirrorWhenNotReadingFromLeft() {
		let bindings = [keyBinding(key: "n", action: 0, switchAction: true)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertEqual(resolution?.action, 0)
	}

	func testReadingFromLeftDoesNotMirrorWithoutSwitchAction() {
		let bindings = [keyBinding(key: "n", action: 0, switchAction: false)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: true)
		XCTAssertEqual(resolution?.action, 0)
	}

	func testActionOutsideMirrorTableIsUnchangedEvenWithSwitchAction() {
		// Key mirror table only covers actions up to 36; an out-of-range action passes through untouched.
		let bindings = [keyBinding(key: "n", action: 999, switchAction: true)]
		let resolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: bindings, readFromLeft: true)
		XCTAssertEqual(resolution?.action, 999)
	}

	// MARK: - Mouse resolution

	func testStandardContextClicksPrecedeMissingAndConflictingAssignments() {
		for (button, modifier): (Int32, Int32) in [(1, 0), (0, 4)] {
			let old = mouseBinding(button: button, modifier: modifier, action: 6, switchAction: true)
			for rows in [[], [old], [old, old]] {
				for fromLeft in [false, true] {
					let result = ViewerActionResolver.resolveMouseAction(button: button, modifier: modifier,
																	  bindings: rows, readFromLeft: fromLeft)
					XCTAssertEqual(result?.action, 59)
					XCTAssertEqual(result?.executable, true)
				}
			}
		}
	}

	func testOnlyUnmodifiedSecondaryAndControlPrimaryClicksAreReserved() {
		for button: Int32 in 0...3 {
			for modifier: Int32 in 0...7 {
				let fixed = (button == 1 && modifier == 0) || (button == 0 && modifier == 4)
				let row = mouseBinding(button: button, modifier: modifier, action: 7)
				let result = ViewerActionResolver.resolveMouseAction(button: button, modifier: modifier,
																	  bindings: [row], readFromLeft: false)
				XCTAssertEqual(result?.action, fixed ? 59 : 7)
			}
		}
	}

	func testMatchingButtonAndModifierReturnsBoundAction() {
		let bindings = [mouseBinding(button: 1, modifier: 2, action: 5)]
		let resolution = ViewerActionResolver.resolveMouseAction(button: 1, modifier: 2, bindings: bindings, readFromLeft: false)
		XCTAssertEqual(resolution?.action, 5)
	}

	func testMouseNoMatchReturnsNil() {
		let bindings = [mouseBinding(button: 1, action: 5)]
		let resolution = ViewerActionResolver.resolveMouseAction(button: 2, modifier: 0, bindings: bindings, readFromLeft: false)
		XCTAssertNil(resolution)
	}

	func testMouseSwitchActionMirrorsWhenReadingFromLeft() {
		let bindings = [mouseBinding(button: 2, action: 6, switchAction: true)]
		let resolution = ViewerActionResolver.resolveMouseAction(button: 2, modifier: 0, bindings: bindings, readFromLeft: true)
		XCTAssertEqual(resolution?.action, 7)
	}

	// The key-side and mouse-side mirror tables cover different action ranges
	// (key: up to 36, mouse: up to 45) - this test pins that documented
	// discrepancy so it isn't accidentally "fixed" by a future edit without
	// noticing it changes behavior.
	func testKeyAndMouseMirrorTablesCoverDifferentRanges() {
		let keyBindings = [keyBinding(key: "n", action: 44, switchAction: true)]
		let keyResolution = ViewerActionResolver.resolveKeyAction(character: unichar(UnicodeScalar("n").value), modifier: 0, bindings: keyBindings, readFromLeft: true)
		XCTAssertEqual(keyResolution?.action, 44, "key mirror table does not cover action 44")

		let mouseBindings = [mouseBinding(button: 2, action: 44, switchAction: true)]
		let mouseResolution = ViewerActionResolver.resolveMouseAction(button: 2, modifier: 0, bindings: mouseBindings, readFromLeft: true)
		XCTAssertEqual(mouseResolution?.action, 45, "mouse mirror table does cover action 44")
	}
}
