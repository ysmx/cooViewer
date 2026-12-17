//
//  ViewerPageNavigationHost.swift
//  cooViewer
//
//  The slice of Controller's page-navigation state and side effects that
//  half-next/top-page/skip/backskip/goto% need, exposed as a protocol so
//  those transitions can be driven and unit tested (via
//  FakeViewerPageNavigationHost) without a real Controller/AppKit stack.
//  See -[Controller(ViewerPageNavigationHost) ...] in Controller_input.m
//  for Controller's conformance.
//

import Foundation

@objc protocol ViewerPageNavigationHost: AnyObject {
	/// Both positions are zero-based. Reading the current spread and setting the
	/// next load position are distinct operations on Controller.
	@objc(co_firstImagePageIndex) func firstPageIndex() -> Int32
	func setNextPageIndex(_ index: Int32)
	var hasSecondImage: Bool { get }
	var pageCount: Int32 { get }

	/// Cancel queued and active prefetches before discarding the buffer.
	func cancelInFlightLoadAndClearBuffer()
	func waitForInFlightLoad()

	func clearBuffer()

	func clearComposedImage()
	func lookahead()
	func imageDisplay()

	@objc(setInfoString:)
	func setInfoString(_ string: String?)
}
