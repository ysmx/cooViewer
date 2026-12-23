//
//  ViewerThumbnailMangaLayout.swift
//  cooViewer
//
//  Pair pages in reading order. The cell places the pair on screen.
//

import Foundation

@objc final class ViewerThumbnailMangaLayout: NSObject {

	/// The index of the other page to pair with `index` for a spread
	/// preview: the next page going forward, the previous page going back.
	@objc static func pairIndex(index: Int32, back: Bool) -> Int32 {
		return back ? index - 1 : index + 1
	}

	/// The page number -isSmallImageOfSize:page: should check the paired image
	/// against, mirroring the same forward/backward offset the real page
	/// viewer uses for spread pairing.
	@objc static func smallCheckPage(index: Int32, back: Bool) -> Int32 {
		return back ? index : index + 2
	}

	/// Whether `index` is already at the end of the book in the direction
	/// of travel, so there's no page left to pair with.
	@objc static func isAtBoundary(index: Int32, back: Bool, count: Int32) -> Bool {
		return back ? (index == 0) : (index == count - 1)
	}
}
