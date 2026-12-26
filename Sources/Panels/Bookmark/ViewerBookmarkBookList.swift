//
//  ViewerBookmarkBookList.swift
//  cooViewer
//
//  Pure operations on the book-level structure the "all bookmarks" screen
//  edits: the ordered list of book names (bookNameArray) paired with the
//  BookSettings-shaped dictionary (allBookmark, name -> per-book dict with
//  "bookmarks"/"alias"/other persisted settings). Continues #57 phase 1's
//  BookmarkStore model layer one level up from ViewerBookmarkList, which
//  operates on a single book's bookmarks array.
//

import Foundation

@objc final class ViewerBookmarkBookListResult: NSObject {
	@objc let names: [String]
	@objc let books: NSDictionary

	init(names: [String], books: NSDictionary) {
		self.names = names
		self.books = books
	}
}

@objc final class ViewerBookmarkBookList: NSObject {

	/// Renames the book at `index` to `newName`, keeping its position in
	/// `names`. Renaming to the book's own current name, or an out-of-range
	/// index, is a no-op (unchanged result, not a failure). Returns nil if
	/// `newName` already names a *different* existing book, so the caller
	/// can beep -- matching the original's collision guard.
	@objc(renamingBookNames:books:atIndex:to:)
	static func renaming(names: [String], books: NSDictionary, atIndex index: Int32, to newName: NSString) -> ViewerBookmarkBookListResult? {
		let i = Int(index)
		guard names.indices.contains(i) else {
			return ViewerBookmarkBookListResult(names: names, books: books)
		}
		let oldName = names[i]
		let newNameString = newName as String
		if oldName == newNameString {
			return ViewerBookmarkBookListResult(names: names, books: books)
		}
		if books[newName] != nil {
			return nil
		}
		guard let bookDic = books[oldName] else {
			return ViewerBookmarkBookListResult(names: names, books: books)
		}

		var newNames = names
		newNames[i] = newNameString
		let newBooks = NSMutableDictionary(dictionary: books)
		newBooks.removeObject(forKey: oldName)
		newBooks[newName] = bookDic
		return ViewerBookmarkBookListResult(names: newNames, books: newBooks)
	}

	/// An empty list keeps the book in the editor. Removing the list altogether
	/// unregisters it and drops records that only contain file metadata.
	@objc(book:replacingBookmarks:)
	static func replacingBookmarks(in book: NSDictionary, with bookmarks: NSArray?) -> NSDictionary? {
		let updated = NSMutableDictionary(dictionary: book)
		updated["bookmarks"] = bookmarks
		return retainedBook(updated)
	}

	@objc(retainedBook:)
	static func retainedBook(_ book: NSDictionary) -> NSDictionary? {
		let metadata: Set<String> = ["alias", "temppath", "fileIdentity", "pagesListFolders", "shelfReadSubFolder", "directoryRecursive", "photoSequence", "imageFolderBook"]
		return book.allKeys.allSatisfy { metadata.contains($0 as? String ?? "") } ? nil : book
	}

	/// Unregister the book in the editor, preserving its other settings.
	@objc(removingBookNames:books:atIndex:)
	static func removingBook(names: [String], books: NSDictionary, atIndex index: Int32) -> ViewerBookmarkBookListResult {
		let i = Int(index)
		guard names.indices.contains(i) else {
			return ViewerBookmarkBookListResult(names: names, books: books)
		}
		let name = names[i]

		let newBooks = NSMutableDictionary(dictionary: books)
		if let bookDic = books[name] as? NSDictionary {
			newBooks[name] = replacingBookmarks(in: bookDic, with: nil)
		}

		var newNames = names
		newNames.remove(at: i)
		return ViewerBookmarkBookListResult(names: newNames, books: newBooks)
	}
}
