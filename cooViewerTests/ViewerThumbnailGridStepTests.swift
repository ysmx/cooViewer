//
//  ViewerThumbnailGridStepTests.swift
//  cooViewerTests
//

import XCTest

final class ViewerThumbnailGridStepTests: XCTestCase {

	func testPositionKeysStayInScreenOrderAndDoNotFillEmptySlots() {
		for ltr in [true, false] {
			let keys = ViewerThumbnailKeys.positions(columns: 3, rows: 2, first: 0, count: 6, current: 4, readFromLeft: ltr)
			XCTAssertEqual(keys, ["y": 0, "u": 1, "i": 2, "h": 3, "j": 4, "k": 5])
		}
		let keys = ViewerThumbnailKeys.positions(columns: 4, rows: 2, first: 0, count: 5, current: 4, readFromLeft: false)
		XCTAssertEqual(keys, ["y": 0, "u": 1, "i": 2, "o": 3, "l": 7])
		let backward = ViewerThumbnailKeys.positions(columns: 4, rows: 2, first: 6, count: 2, current: -1, readFromLeft: false)
		XCTAssertEqual(backward, ["h": 4, "j": 5])
		XCTAssertEqual(ViewerThumbnailKeys.positions(columns: 2, rows: 1, first: 0, count: 2, current: 1, readFromLeft: true), ["h": 0, "k": 1])
		XCTAssertEqual(ViewerThumbnailKeys.positions(columns: 1, rows: 1, first: 0, count: 1, current: 0, readFromLeft: false), ["j": 0])
	}

	func testPositionKeysIncludePreviousAndNextNeighborsAndMoveInwardAtEdges() {
		let rtl = ViewerThumbnailKeys.positions(columns: 8, rows: 4, first: 0, count: 32, current: 19, readFromLeft: false)
		XCTAssertEqual(rtl, ["y": 18, "u": 19, "i": 20, "o": 21, "h": 26, "j": 27, "k": 28, "l": 29])
		let end = ViewerThumbnailKeys.positions(columns: 5, rows: 3, first: 0, count: 15, current: 14, readFromLeft: false)
		XCTAssertEqual(end, ["y": 5, "u": 6, "i": 7, "o": 8, "h": 10, "j": 11, "k": 12, "l": 13])
		let start = ViewerThumbnailKeys.positions(columns: 20, rows: 30, first: 0, count: 600, current: -1, readFromLeft: false)
		XCTAssertEqual(start, ["y": 16, "u": 17, "i": 18, "o": 19, "h": 36, "j": 37, "k": 38, "l": 39])
	}

	func testNoPositionKeyCanReferToAnEmptySlotOrMissTheCurrentItem() {
		let sizes = (1...9).flatMap { columns in (1...9).map { (columns, $0) } }
		for (columns, rows) in sizes + [(20, 30), (100, 100)] {
			let total = columns * rows
			for first in [0, 1, total - 1] where first < total {
				for count in [1, max(1, total - first - 2), total - first] {
					for ltr in [true, false] {
						for current in [first, first + count / 2, first + count - 1] {
							let mapping = ViewerThumbnailKeys.positions(columns: columns, rows: rows, first: first, count: count, current: current, readFromLeft: ltr)
							let slots = mapping.values.map { index in
								(index / columns) * columns + (ltr ? index % columns : columns - 1 - index % columns)
							}
							XCTAssertTrue(slots.contains(current))
							XCTAssertTrue(slots.allSatisfy((first..<(first + count)).contains))
							XCTAssertLessThanOrEqual(slots.count, 8)
							XCTAssertEqual(Set(slots).count, mapping.count)
						}
					}
				}
			}
		}
	}

	// 3 columns x 2 rows throughout.

	func testForwardLeftToRightWalksRightThenWrapsDown() {
		let mid = ViewerThumbnailGridStep.step(afterColumn: 0, row: 0, columns: 3, rows: 2, back: false, readFromLeft: true)
		XCTAssertEqual(mid.column, 1); XCTAssertEqual(mid.row, 0); XCTAssertFalse(mid.done)

		let wrap = ViewerThumbnailGridStep.step(afterColumn: 2, row: 0, columns: 3, rows: 2, back: false, readFromLeft: true)
		XCTAssertEqual(wrap.column, 0); XCTAssertEqual(wrap.row, 1); XCTAssertFalse(wrap.done)

		let end = ViewerThumbnailGridStep.step(afterColumn: 2, row: 1, columns: 3, rows: 2, back: false, readFromLeft: true)
		XCTAssertTrue(end.done)
	}

	func testForwardRightToLeftWalksLeftThenWrapsDown() {
		let mid = ViewerThumbnailGridStep.step(afterColumn: 2, row: 0, columns: 3, rows: 2, back: false, readFromLeft: false)
		XCTAssertEqual(mid.column, 1); XCTAssertEqual(mid.row, 0); XCTAssertFalse(mid.done)

		let wrap = ViewerThumbnailGridStep.step(afterColumn: 0, row: 0, columns: 3, rows: 2, back: false, readFromLeft: false)
		XCTAssertEqual(wrap.column, 2); XCTAssertEqual(wrap.row, 1); XCTAssertFalse(wrap.done)

		let end = ViewerThumbnailGridStep.step(afterColumn: 0, row: 1, columns: 3, rows: 2, back: false, readFromLeft: false)
		XCTAssertTrue(end.done)
	}

	func testBackwardLeftToRightWalksLeftThenWrapsUp() {
		let mid = ViewerThumbnailGridStep.step(afterColumn: 2, row: 1, columns: 3, rows: 2, back: true, readFromLeft: true)
		XCTAssertEqual(mid.column, 1); XCTAssertEqual(mid.row, 1); XCTAssertFalse(mid.done)

		let wrap = ViewerThumbnailGridStep.step(afterColumn: 0, row: 1, columns: 3, rows: 2, back: true, readFromLeft: true)
		XCTAssertEqual(wrap.column, 2); XCTAssertEqual(wrap.row, 0); XCTAssertFalse(wrap.done)

		let end = ViewerThumbnailGridStep.step(afterColumn: 0, row: 0, columns: 3, rows: 2, back: true, readFromLeft: true)
		XCTAssertTrue(end.done)
	}

	func testBackwardRightToLeftWalksRightThenWrapsUp() {
		let mid = ViewerThumbnailGridStep.step(afterColumn: 0, row: 1, columns: 3, rows: 2, back: true, readFromLeft: false)
		XCTAssertEqual(mid.column, 1); XCTAssertEqual(mid.row, 1); XCTAssertFalse(mid.done)

		let wrap = ViewerThumbnailGridStep.step(afterColumn: 2, row: 1, columns: 3, rows: 2, back: true, readFromLeft: false)
		XCTAssertEqual(wrap.column, 0); XCTAssertEqual(wrap.row, 0); XCTAssertFalse(wrap.done)

		let end = ViewerThumbnailGridStep.step(afterColumn: 2, row: 0, columns: 3, rows: 2, back: true, readFromLeft: false)
		XCTAssertTrue(end.done)
	}

	func testSingleColumnGridWrapsOnEveryStep() {
		let wrap = ViewerThumbnailGridStep.step(afterColumn: 0, row: 0, columns: 1, rows: 3, back: false, readFromLeft: true)
		XCTAssertEqual(wrap.column, 0); XCTAssertEqual(wrap.row, 1); XCTAssertFalse(wrap.done)

		let end = ViewerThumbnailGridStep.step(afterColumn: 0, row: 2, columns: 1, rows: 3, back: false, readFromLeft: true)
		XCTAssertTrue(end.done)
	}
}
