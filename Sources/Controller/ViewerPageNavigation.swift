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

	// The navigation policy has already resolved the destination. Only the
	// proposed width depends on presentation and the half-page command.
	@objc(previousRangeEndingAt:spread:half:)
	static func previousRange(endingAt index: Int, spread: Bool, half: Bool) -> NSRange {
		guard index >= 0 else { return NSRange() }
		let length = spread && !half && index > 0 ? 2 : 1
		return NSRange(location: index + 1 - length, length: length)
	}

	@objc static func performHalfNext(host: ViewerPageNavigationHost) {
		if host.hasSecondImage {
			performSkip(host: host, value: 1)
		} else {
			// A single page uses normal advancement, including the end-of-book policy.
			host.collectReadyPages()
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

	/// A bookmark supersedes any pending move.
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
