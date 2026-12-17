//
//  FakeViewerPageNavigationHost.swift
//  cooViewerTests
//
//  In-memory ViewerPageNavigationHost test double: records the state
//  ViewerPageNavigation's transitions leave behind, and how many times
//  (and in what order relative to state changes) each side-effecting
//  method was called - without touching a real Controller/AppKit stack.
//

import Foundation

final class FakeViewerPageNavigationHost: NSObject, ViewerPageNavigationHost {
	var displayedIndex: Int32 = 0
	var hasSecondImage = false
	var pageCount: Int32 = 100
	private(set) var nextIndex: Int32?
	private(set) var cancelInFlightLoadAndClearBufferCallCount = 0
	private(set) var waitForInFlightLoadCallCount = 0
	private(set) var clearBufferCallCount = 0
	private(set) var clearComposedImageCallCount = 0
	private(set) var lookaheadCallCount = 0
	private(set) var imageDisplayCallCount = 0
	private(set) var infoStrings: [String?] = []

	func firstPageIndex() -> Int32 { displayedIndex }
	func setNextPageIndex(_ index: Int32) { nextIndex = index }
	func cancelInFlightLoadAndClearBuffer() { cancelInFlightLoadAndClearBufferCallCount += 1 }
	func waitForInFlightLoad() { waitForInFlightLoadCallCount += 1 }
	func clearBuffer() { clearBufferCallCount += 1 }
	func clearComposedImage() { clearComposedImageCallCount += 1 }
	func lookahead() { lookaheadCallCount += 1 }
	func imageDisplay() { imageDisplayCallCount += 1 }
	func setInfoString(_ string: String?) { infoStrings.append(string) }
}
