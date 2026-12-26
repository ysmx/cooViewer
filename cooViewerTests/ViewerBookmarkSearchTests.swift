//
//  ViewerBookmarkSearchTests.swift
//  cooViewerTests
//

import XCTest

final class ViewerBookmarkSearchTests: XCTestCase {

	private let pages: [NSNumber] = [30, 10, 50, 20, 40] // deliberately unsorted

	private func page(from current: NSNumber, forward: Bool, in marks: [NSNumber]? = nil) -> NSNumber? {
		let values = marks ?? pages
		let index = ViewerBookmarkSearch.firstIndex(in: values, after: current, forward: forward) { _ in true }
		return index == NSNotFound ? nil : values[index]
	}

	func testOnlyCandidatesUpToTheFirstValidFileAreChecked() {
		let marks = (1...1000).map { NSNumber(value: $0) }.reversed()
		var visited: [Int] = []
		let result = ViewerBookmarkSearch.firstIndex(in: Array(marks), after: 500, forward: true) { index in
			visited.append(index)
			return index != 499
		}
		XCTAssertEqual(visited, [499, 498])
		XCTAssertEqual(result, 498)
		XCTAssertEqual(ViewerBookmarkSearch.firstIndex(in: pages, after: nil, forward: false) { _ in true }, 2)
		XCTAssertEqual(ViewerBookmarkSearch.firstIndex(in: pages, after: nil, forward: true) { _ in true }, 1)
	}

	func testNextBookmarkPageFindsTheSmallestPageGreaterThanCurrent() {
		XCTAssertEqual(page(from: 25, forward: true), 30)
		XCTAssertEqual(page(from: 10, forward: true), 20)
	}

	func testNextBookmarkPageReturnsNilWhenAlreadyAtOrPastTheLastBookmark() {
		XCTAssertNil(page(from: 50, forward: true))
		XCTAssertNil(page(from: 60, forward: true))
	}

	func testPreviousBookmarkPageFindsTheLargestPageLessThanCurrent() {
		XCTAssertEqual(page(from: 35, forward: false), 30)
		XCTAssertEqual(page(from: 50, forward: false), 40)
	}

	func testPreviousBookmarkPageReturnsNilWhenAlreadyAtOrBeforeTheFirstBookmark() {
		XCTAssertNil(page(from: 10, forward: false))
		XCTAssertNil(page(from: 5, forward: false))
	}

	func testEmptyBookmarkListReturnsNilForBothDirections() {
		XCTAssertNil(page(from: 0, forward: true, in: []))
		XCTAssertNil(page(from: 0, forward: false, in: []))
	}
}
