//
//  ViewerPageNavigation.swift
//  cooViewer
//
//  Drives the half-next/top-page/skip/backskip/goto% page transitions
//  (previously duplicated across the key and mouse action switches) through
//  ViewerPageNavigationHost, so the full transition - including buffer
//  adjustment and call ordering - is exercised by ViewerPageNavigationTests
//  via FakeViewerPageNavigationHost, not just the pure arithmetic in
//  ViewerPageGeometry.
//

import Foundation

@objc final class ViewerPageNavigation: NSObject {

	// Zero-based candidate range. An empty range means the book boundary
	// must be handled by the caller (stay or change books).
	@objc(previousRangeForEnd:count:paired:spread:half:wrap:)
	static func previousRange(end: Int, count: Int, paired: Bool, spread: Bool, half: Bool, wrap: Bool) -> NSRange {
		let width = paired ? 2 : 1
		guard end >= width, end <= count else { return NSRange() }
		let start = end - width
		if start == 0 && !wrap { return NSRange() }
		let limit = start == 0 ? count : start
		let singleStep = !spread || half
		let length = min(limit, singleStep ? 1 : 2)
		return NSRange(location: limit - length, length: length)
	}

	@objc static func performHalfNext(host: ViewerPageNavigationHost) {
		if host.hasSecondImage {
			performSkip(host: host, value: 1)
		} else {
			// A single page uses normal advancement, including the end-of-book policy.
			host.waitForInFlightLoad()
			host.imageDisplay()
		}
	}

	@objc static func performTopPage(host: ViewerPageNavigationHost) {
		guard host.firstPageIndex() > 0 else { return }
		performJump(host: host, index: 0)
	}

	@objc static func performSkip(host: ViewerPageNavigationHost, value: Int32) {
		move(host: host, offset: Int(value))
	}

	@objc static func performBackskip(host: ViewerPageNavigationHost, value: Int32) {
		move(host: host, offset: -Int(value))
	}

	private static func move(host: ViewerPageNavigationHost, offset: Int) {
		let current = host.firstPageIndex()
		let target = ViewerPageGeometry.offsetTarget(firstIndex: current, count: host.pageCount, offset: offset)
		guard target != current else { return }
		performJump(host: host, index: target)
	}

	@objc static func performGotoPercent(host: ViewerPageNavigationHost, percent: Float) {
		performJump(host: host, index: ViewerPageGeometry.gotoPercentTarget(count: host.pageCount, percent: percent))
	}

	@objc static func performJump(host: ViewerPageNavigationHost, index: Int32) {
		guard host.pageCount > 0 else { return }
		host.cancelInFlightLoadAndClearBuffer()
		host.setNextPageIndex(min(max(0, index), host.pageCount - 1))
		host.clearComposedImage()
		host.lookahead()
		host.imageDisplay()
	}

	/// Bookmark navigation has already joined the pending image load.
	@objc static func performBookmarkJump(host: ViewerPageNavigationHost, page: Int32, title: String?) {
		// A bookmark may outlive a page removed from a folder or archive.
		guard page > 0, page <= host.pageCount else { return }
		host.setNextPageIndex(page - 1)
		host.clearBuffer()
		host.clearComposedImage()
		host.lookahead()
		host.imageDisplay()
		host.setInfoString(title)
	}
}
