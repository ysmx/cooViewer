//
//  ViewerPageNavigationTests.swift
//  cooViewerTests
//

import XCTest

final class ViewerPageNavigationTests: XCTestCase {

	func testPreviousRangeAtBookBoundaries() {
		for count in 0...3 {
			for half in [false, true] {
				let wrap = ViewerPageNavigation.previousRange(end: 1, count: count, paired: false, spread: true, half: half, wrap: true)
				XCTAssertEqual(NSMaxRange(wrap), count)
				XCTAssertEqual(wrap.length, min(count, half ? 1 : 2))
				XCTAssertEqual(ViewerPageNavigation.previousRange(end: 1, count: count, paired: false, spread: true, half: half, wrap: false).length, 0)
			}
		}
	}

	func testPreviousSpreadAndHalfStep() {
		for half in [false, true] {
			let range = ViewerPageNavigation.previousRange(end: 5, count: 6, paired: true, spread: true, half: half, wrap: false)
			XCTAssertEqual(range, half ? NSRange(location: 2, length: 1) : NSRange(location: 1, length: 2))
		}
	}

	func testHalfStepBackFromSingleLastPageMovesOnePageInSpreadMode() {
		XCTAssertEqual(ViewerPageNavigation.previousRange(end: 40, count: 40, paired: false, spread: true, half: true, wrap: false),
			NSRange(location: 38, length: 1))
	}

	func testHalfNextStartsAtTheSecondImageAndRebuildsTheBuffer() {
		for index: Int32 in [0, 15, 38] {
			let host = FakeViewerPageNavigationHost()
			host.displayedIndex = index
			host.pageCount = 40
			host.hasSecondImage = true
			ViewerPageNavigation.performHalfNext(host: host)
			XCTAssertEqual(host.nextIndex, index + 1)
			XCTAssertEqual(host.cancelInFlightLoadAndClearBufferCallCount, 1)
			XCTAssertEqual(host.clearComposedImageCallCount, 1)
			XCTAssertEqual(host.lookaheadCallCount, 1)
			XCTAssertEqual(host.imageDisplayCallCount, 1)
		}
	}

	func testHalfNextOnASinglePageUsesNormalAdvancement() {
		let host = FakeViewerPageNavigationHost()
		ViewerPageNavigation.performHalfNext(host: host)
		XCTAssertNil(host.nextIndex)
		XCTAssertEqual(host.waitForInFlightLoadCallCount, 1)
		XCTAssertEqual(host.imageDisplayCallCount, 1)
	}

	func testTopPageFromSecondAndThirdPages() {
		let host = FakeViewerPageNavigationHost()
		host.displayedIndex = 1
		host.hasSecondImage = true
		ViewerPageNavigation.performTopPage(host: host)
		XCTAssertEqual(host.nextIndex, 0)
		XCTAssertEqual(host.imageDisplayCallCount, 1)
	}

	func testTopPageAtStartLeavesTheSpreadAlone() {
		let host = FakeViewerPageNavigationHost()
		ViewerPageNavigation.performTopPage(host: host)
		XCTAssertNil(host.nextIndex)
		XCTAssertEqual(host.imageDisplayCallCount, 0)
	}

	func testSkipRoundTripRelativeToFirstPageInBothLayouts() {
		for paired in [false, true] {
			let host = FakeViewerPageNavigationHost()
			host.displayedIndex = 15
			host.hasSecondImage = paired
			ViewerPageNavigation.performSkip(host: host, value: 10)
			XCTAssertEqual(host.nextIndex, 25)
			host.displayedIndex = host.nextIndex ?? 0
			ViewerPageNavigation.performBackskip(host: host, value: 10)
			XCTAssertEqual(host.nextIndex, 15)
			XCTAssertEqual(host.cancelInFlightLoadAndClearBufferCallCount, 2)
			XCTAssertEqual(host.imageDisplayCallCount, 2)
		}
	}

	func testSkipAtBookBoundariesNeverReversesDirection() {
		for count: Int32 in [1, 2, 40] {
			let host = FakeViewerPageNavigationHost()
			host.pageCount = count
			host.displayedIndex = count - 1
			ViewerPageNavigation.performSkip(host: host, value: 10)
			XCTAssertNil(host.nextIndex)
			host.displayedIndex = 0
			ViewerPageNavigation.performBackskip(host: host, value: 10)
			XCTAssertNil(host.nextIndex)
			XCTAssertEqual(host.imageDisplayCallCount, 0)
		}
	}

	func testJumpDoesNotAttemptToLoadAnEmptyBook() {
		let host = FakeViewerPageNavigationHost()
		host.pageCount = 0
		ViewerPageNavigation.performJump(host: host, index: 0)
		XCTAssertNil(host.nextIndex)
		XCTAssertEqual(host.lookaheadCallCount, 0)
	}

	// MARK: - performGotoPercent

	func testGotoPercentJumpsToTheProportionalPageAndClearsComposedImage() {
		let host = FakeViewerPageNavigationHost()
		host.pageCount = 200

		ViewerPageNavigation.performGotoPercent(host: host, percent: 0.5)

		XCTAssertEqual(host.nextIndex, 100)
		XCTAssertEqual(host.cancelInFlightLoadAndClearBufferCallCount, 1)
		XCTAssertEqual(host.clearComposedImageCallCount, 1)
		XCTAssertEqual(host.lookaheadCallCount, 1)
		XCTAssertEqual(host.imageDisplayCallCount, 1)
	}

	// MARK: - performBookmarkJump

	func testBookmarkJumpLandsOnPageMinusOneAndShowsTheTitle() {
		let host = FakeViewerPageNavigationHost()
		host.displayedIndex = 4

		ViewerPageNavigation.performBookmarkJump(host: host, page: 30, title: "chapter 3")

		XCTAssertEqual(host.nextIndex, 29)
		XCTAssertEqual(host.clearBufferCallCount, 1)
		XCTAssertEqual(host.clearComposedImageCallCount, 1)
		XCTAssertEqual(host.lookaheadCallCount, 1)
		XCTAssertEqual(host.imageDisplayCallCount, 1)
		XCTAssertEqual(host.infoStrings, ["chapter 3"])
	}

	func testMissingBookmarkPagesLeaveTheCurrentSpreadAndBufferIntact() {
		for page: Int32 in [.min, -1, 0, 41, .max] {
			let host = FakeViewerPageNavigationHost()
			host.pageCount = 40
			host.displayedIndex = 15
			host.hasSecondImage = true
			ViewerPageNavigation.performBookmarkJump(host: host, page: page, title: "removed")
			XCTAssertNil(host.nextIndex)
			XCTAssertEqual(host.clearBufferCallCount, 0)
			XCTAssertEqual(host.clearComposedImageCallCount, 0)
			XCTAssertEqual(host.lookaheadCallCount, 0)
			XCTAssertEqual(host.imageDisplayCallCount, 0)
			XCTAssertTrue(host.infoStrings.isEmpty)
		}
	}

	func testBookmarkJumpNeverCancelsAnInFlightLoad() {
		let host = FakeViewerPageNavigationHost()

		ViewerPageNavigation.performBookmarkJump(host: host, page: 1, title: nil)

		XCTAssertEqual(host.cancelInFlightLoadAndClearBufferCallCount, 0)
		XCTAssertEqual(host.waitForInFlightLoadCallCount, 0)
	}

	func testBookmarkJumpPassesThroughANilTitle() {
		let host = FakeViewerPageNavigationHost()

		ViewerPageNavigation.performBookmarkJump(host: host, page: 1, title: nil)

		XCTAssertEqual(host.infoStrings, [nil])
	}
}
