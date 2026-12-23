//
//  ViewerThumbnailGridStepTests.swift
//  cooViewerTests
//

import XCTest
import Carbon.HIToolbox

final class ViewerThumbnailGridStepTests: XCTestCase {

	func testPositionKeysStayInScreenOrderAndDoNotFillEmptySlots() {
		for ltr in [true, false] {
			let keys = ViewerThumbnailKeys.positions(columns: 3, rows: 2, first: 0, count: 6, current: 4, readFromLeft: ltr)
			XCTAssertEqual(keys, [kVK_ANSI_U: 0, kVK_ANSI_I: 1, kVK_ANSI_O: 2, kVK_ANSI_J: 3, kVK_ANSI_K: 4, kVK_ANSI_L: 5])
		}
		let keys = ViewerThumbnailKeys.positions(columns: 4, rows: 2, first: 0, count: 5, current: 4, readFromLeft: false)
		XCTAssertEqual(keys, [kVK_ANSI_Y: 0, kVK_ANSI_U: 1, kVK_ANSI_I: 2, kVK_ANSI_O: 3, kVK_ANSI_L: 7])
		let backward = ViewerThumbnailKeys.positions(columns: 4, rows: 2, first: 6, count: 2, current: -1, readFromLeft: false)
		XCTAssertEqual(backward, [kVK_ANSI_H: 4, kVK_ANSI_J: 5])
		XCTAssertEqual(ViewerThumbnailKeys.positions(columns: 2, rows: 1, first: 0, count: 2, current: 1, readFromLeft: true), [kVK_ANSI_J: 0, kVK_ANSI_L: 1])
		XCTAssertEqual(ViewerThumbnailKeys.positions(columns: 1, rows: 1, first: 0, count: 1, current: 0, readFromLeft: false), [kVK_ANSI_K: 0])
		XCTAssertEqual(ViewerThumbnailKeys.positions(columns: 1, rows: 3, first: 0, count: 3, current: 2, readFromLeft: false),
					   [kVK_ANSI_I: 0, kVK_ANSI_K: 1, kVK_ANSI_Comma: 2])
		let two = ViewerThumbnailKeys.positions(columns: 2, rows: 3, first: 0, count: 6, current: 0, readFromLeft: true)
		XCTAssertEqual(two[kVK_ANSI_M], 4)
		XCTAssertEqual(two[kVK_ANSI_Period], 5)
	}

	func testFiveByThreeGridMapsAllFifteenSlotsDirectly() {
		let codes = [kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P,
					 kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon,
					 kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash]
		for ltr in [true, false] {
			let mapping = ViewerThumbnailKeys.positions(columns: 5, rows: 3, first: 0, count: 15, current: 0, readFromLeft: ltr)
			XCTAssertEqual(codes.compactMap { mapping[$0] }, Array(0..<15))
		}
		XCTAssertTrue(ViewerThumbnailKeys.positions(columns: 6, rows: 3, first: 0, count: 18, current: 0, readFromLeft: false).isEmpty)
		XCTAssertTrue(ViewerThumbnailKeys.positions(columns: 5, rows: 4, first: 0, count: 20, current: 0, readFromLeft: false).isEmpty)
	}

	func testNoPositionKeyCanReferToAnEmptySlotAndAllPopulatedSlotsAreCovered() {
		let sizes = (1...5).flatMap { columns in (1...3).map { (columns, $0) } }
		for (columns, rows) in sizes {
			let total = columns * rows
			for first in [0, 1, total - 1] where first < total {
				for count in [1, max(1, total - first - 2), total - first] {
					for ltr in [true, false] {
						for current in [first, first + count / 2, first + count - 1] {
							let mapping = ViewerThumbnailKeys.positions(columns: columns, rows: rows, first: first, count: count, current: current, readFromLeft: ltr)
							let slots = mapping.values.map { index in
								(index / columns) * columns + (ltr ? index % columns : columns - 1 - index % columns)
							}
							XCTAssertEqual(mapping.count, min(count, total - first))
							XCTAssertTrue(slots.contains(current))
							XCTAssertTrue(slots.allSatisfy((first..<(first + count)).contains))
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
