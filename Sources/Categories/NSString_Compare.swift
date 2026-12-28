//
//  NSString_Compare.swift
//  cooViewer
//

import Foundation
import CoreServices

extension NSString {

	private static let finderCompareOptions: UCCollateOptions = UCCollateOptions(
		kUCCollateComposeInsensitiveMask
		| kUCCollateWidthInsensitiveMask
		| kUCCollateCaseInsensitiveMask
		| kUCCollateDigitsOverrideMask
		| kUCCollateDigitsAsNumberMask
		| kUCCollatePunctuationSignificantMask
	)

	@objc(finderCompareS:)
	func co_finderCompareS(_ aString: NSString) -> ComparisonResult {
		let length1 = self.length
		let length2 = aString.length
		// Share one temporary allocation, including for paths longer than PATH_MAX in archives.
		return withUnsafeTemporaryAllocation(of: UniChar.self, capacity: max(1, length1 + length2)) { buffer in
			let lhs = buffer.baseAddress!
			let rhs = lhs.advanced(by: length1)
			getCharacters(lhs)
			aString.getCharacters(rhs)
			var order: Int32 = 0
			UCCompareTextDefault(NSString.finderCompareOptions, lhs, length1, rhs, length2, nil, &order)
			// UCCompareTextDefault guarantees the sign, not a magnitude of one.
			if order < 0 { return .orderedAscending }
			if order > 0 { return .orderedDescending }
			return .orderedSame
		}
	}

	@objc(versionCompare:)
	func co_versionCompare(_ otherString: NSString) -> ComparisonResult {
		let selfParts = (self as String).components(separatedBy: "b")
		let otherParts = (otherString as String).components(separatedBy: "b")
		let ver = selfParts[0]
		let otherVer = otherParts[0]
		let beta = selfParts.count == 2 ? selfParts[1] : nil
		let otherBeta = otherParts.count == 2 ? otherParts[1] : nil

		let result = ver.compare(otherVer)
		if result != .orderedSame {
			return result
		}
		if beta == nil { return .orderedDescending }
		if otherBeta == nil { return .orderedAscending }
		return beta!.compare(otherBeta!)
	}
}

@objc final class ViewerFileSort: NSObject {
	@objc(paths:sortedByDate:)
	static func paths(_ paths: [NSString], sortedByDate key: FileAttributeKey) -> [NSString] {
		sortedPaths(paths) { date(at: $0, key: key) }
	}

	static func date(at path: NSString, key: FileAttributeKey) -> Date? {
		var info = stat()
		if key == .modificationDate, lstat(path.fileSystemRepresentation, &info) == 0, info.st_mode & S_IFMT == S_IFREG {
			// Change epochs before dividing nanoseconds to match Foundation's rounding.
			let time = info.st_mtimespec
			let seconds = Double(time.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate
			return Date(timeIntervalSinceReferenceDate: seconds + Double(time.tv_nsec) / 1_000_000_000)
		}
		// Preserve Foundation's handling of symlinks, including dangling links.
		return (try? FileManager.default.attributesOfItem(atPath: path.resolvingSymlinksInPath))?[key] as? Date
	}

	// Search hits have unrelated roots. Only a tie in the visible name
	// should make the enclosing directory affect the position of a book.
	@objc(searchPaths:sort:descending:operation:)
	static func searchPaths(_ paths: [NSString], sort: Int, descending: Bool, operation: Operation?) -> [NSString]? {
		let key: FileAttributeKey? = sort == 2 ? .creationDate : sort == 3 ? .modificationDate : nil
		var entries: [(path: NSString, name: NSString, date: Date?)] = []
		entries.reserveCapacity(paths.count)
		for path in paths {
			if operation?.isCancelled == true { return nil }
			entries.append((path, path.lastPathComponent as NSString, key.flatMap { date(at: path, key: $0) }))
		}
		do {
			try entries.sort { lhs, rhs in
				if operation?.isCancelled == true { throw CocoaError(.userCancelled) }
				if lhs.date != rhs.date { return (lhs.date ?? .distantPast) < (rhs.date ?? .distantPast) }
				let name = lhs.name.co_finderCompareS(rhs.name)
				if name != .orderedSame { return name == .orderedAscending }
				let parent = (lhs.path.deletingLastPathComponent as NSString)
					.co_finderCompareS(rhs.path.deletingLastPathComponent as NSString)
				if parent != .orderedSame { return parent == .orderedAscending }
				return (lhs.path as String).utf8.lexicographicallyPrecedes((rhs.path as String).utf8)
			}
		} catch {
			return nil
		}
		if descending { entries.reverse() }
		return entries.map(\.path)
	}

	static func sortedPaths(_ paths: [NSString], dateForPath: (NSString) -> Date?) -> [NSString] {
		var entries = paths.map { (path: $0, date: dateForPath($0)) }
		entries.sort { lhs, rhs in
			switch (lhs.date, rhs.date) {
			case let (a?, b?) where a != b: return a < b
			case (nil, _?): return true
			case (_?, nil): return false
			default: return lhs.path.co_finderCompareS(rhs.path) == .orderedAscending
			}
		}
		return entries.map(\.path)
	}
}
