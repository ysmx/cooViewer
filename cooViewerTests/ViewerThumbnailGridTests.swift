//
//  ViewerThumbnailGridTests.swift
//  cooViewerTests
//

import XCTest
import Carbon.HIToolbox

final class ViewerThumbnailGridTests: XCTestCase {

	func testPositionKeysStayInScreenOrderAndDoNotFillEmptySlots() {
		for ltr in [true, false] {
			let keys = ViewerThumbnailGrid.positions(columns: 3, rows: 2, count: 6, readFromLeft: ltr)
			XCTAssertEqual(keys, [kVK_ANSI_U: 0, kVK_ANSI_I: 1, kVK_ANSI_O: 2, kVK_ANSI_J: 3, kVK_ANSI_K: 4, kVK_ANSI_L: 5])
		}
		let keys = ViewerThumbnailGrid.positions(columns: 4, rows: 2, count: 5, readFromLeft: false)
		XCTAssertEqual(keys, [kVK_ANSI_Y: 0, kVK_ANSI_U: 1, kVK_ANSI_I: 2, kVK_ANSI_O: 3, kVK_ANSI_L: 7])
		let partial = ViewerThumbnailGrid.positions(columns: 4, rows: 2, count: 2, readFromLeft: false)
		XCTAssertEqual(partial, [kVK_ANSI_I: 2, kVK_ANSI_O: 3])
		XCTAssertEqual(ViewerThumbnailGrid.positions(columns: 2, rows: 1, count: 2, readFromLeft: true), [kVK_ANSI_J: 0, kVK_ANSI_L: 1])
		XCTAssertEqual(ViewerThumbnailGrid.positions(columns: 1, rows: 1, count: 1, readFromLeft: false), [kVK_ANSI_K: 0])
		XCTAssertEqual(ViewerThumbnailGrid.positions(columns: 1, rows: 3, count: 3, readFromLeft: false),
					   [kVK_ANSI_I: 0, kVK_ANSI_K: 1, kVK_ANSI_Comma: 2])
		let two = ViewerThumbnailGrid.positions(columns: 2, rows: 3, count: 6, readFromLeft: true)
		XCTAssertEqual(two[kVK_ANSI_M], 4)
		XCTAssertEqual(two[kVK_ANSI_Period], 5)
	}

	func testFiveByThreeGridMapsAllFifteenSlotsDirectly() {
		let codes = [kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P,
					 kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon,
					 kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash]
		for ltr in [true, false] {
			let mapping = ViewerThumbnailGrid.positions(columns: 5, rows: 3, count: 15, readFromLeft: ltr)
			XCTAssertEqual(codes.compactMap { mapping[$0] }, Array(0..<15))
		}
		XCTAssertTrue(ViewerThumbnailGrid.positions(columns: 6, rows: 3, count: 18, readFromLeft: false).isEmpty)
		XCTAssertTrue(ViewerThumbnailGrid.positions(columns: 5, rows: 4, count: 20, readFromLeft: false).isEmpty)
	}

	func testEveryPartialGridStartsAtTheTopAndCoversExactlyItsPopulatedCells() {
		for rows in 1...3 {
			for columns in 1...5 {
				for left in [true, false] {
					var order: [Int] = []
					for row in 0..<rows {
						let line = Array((row * columns)..<((row + 1) * columns))
						order += left ? line : Array(line.reversed())
					}
					for count in 0...rows * columns {
						let cells = (0..<count).map {
							ViewerThumbnailGrid.index(forSlot: $0, columns: columns, readFromLeft: left)
						}
						let keys = ViewerThumbnailGrid.positions(columns: columns, rows: rows, count: count, readFromLeft: left)
						XCTAssertEqual(cells, Array(order.prefix(count)))
						XCTAssertEqual(keys.count, count)
						XCTAssertEqual(Set(keys.values), Set(cells))
					}
				}
			}
		}
	}

	func testThreeByThreeWalksAcrossEachRowInReadingOrder() {
		for (left, order) in [(false, [2, 1, 0, 5, 4, 3, 8, 7, 6]), (true, Array(0..<9))] {
			let cells = (0..<9).map {
				ViewerThumbnailGrid.index(forSlot: $0, columns: 3, readFromLeft: left)
			}
			XCTAssertEqual(cells, order)
		}
	}
}
