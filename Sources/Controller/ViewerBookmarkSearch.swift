//
//  ViewerBookmarkSearch.swift
//  cooViewer
//
//  Pure bookmark-page search logic shared by -nextBookmark/-backBookmark,
//  kept free of any Controller state so it can be unit tested directly.
//

import Foundation

@objc final class ViewerBookmarkSearch: NSObject {

	/// Order candidates in memory first. Checking the identity of a folder
	/// item may require disk I/O and is only necessary up to the first hit.
	/// A nil origin starts at the boundary (including wrap to another book).
	@objc(firstIndexInPages:afterPage:forward:accepting:)
	static func firstIndex(in pages: [NSNumber], after current: NSNumber?, forward: Bool,
						   accepting: (Int) -> Bool) -> Int {
		let origin = current?.intValue
		let numbers = pages.map(\.intValue)
		let candidates = numbers.indices.filter { index in
			let page = numbers[index]
			guard page > 0 else { return false }
			guard let origin else { return true }
			return forward ? page > origin : page < origin
		}.sorted { a, b in
			forward ? numbers[a] < numbers[b] : numbers[a] > numbers[b]
		}
		return candidates.first(where: accepting) ?? NSNotFound
	}
}
