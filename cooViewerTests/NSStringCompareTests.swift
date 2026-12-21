//
//  NSStringCompareTests.swift
//  cooViewerTests
//

import XCTest

final class NSStringCompareTests: XCTestCase {

	// MARK: - finderCompareS:

	func testFinderCompareSOrdersDigitsAsNumbersNotLexicographically() {
		// kUCCollateDigitsAsNumberMask means "img2" < "img10" (2 < 10), unlike a
		// plain lexicographic compare where "img10" < "img2" ('1' < '2').
		//
		// UCCompareTextDefault's `order` output is a raw magnitude, not
		// necessarily exactly -1/0/1 (matching the original Objective-C, which
		// also just cast the raw SInt32 straight to NSComparisonResult) - only
		// its sign is a meaningful/guaranteed contract, which is all
		// sortUsingSelector: relies on.
		let img2: NSString = "img2.png"
		let img10: NSString = "img10.png"
		XCTAssertLessThan(img2.co_finderCompareS(img10).rawValue, 0)
		XCTAssertGreaterThan(img10.co_finderCompareS(img2).rawValue, 0)
	}

	func testFinderCompareSIsCaseInsensitive() {
		// kUCCollateCaseInsensitiveMask lets case act only as a low-priority
		// tie-breaker (a pure case difference doesn't come back as an exact
		// .orderedSame), so what actually matters for sorting is that a real
		// letter difference always dominates a mere case difference.
		let upperA: NSString = "ABC"
		let lowerD: NSString = "abd"
		XCTAssertLessThan(upperA.co_finderCompareS(lowerD).rawValue, 0)
	}

	func testFinderCompareSOrdersPlainStringsAlphabetically() {
		let apple: NSString = "apple"
		let banana: NSString = "banana"
		XCTAssertLessThan(apple.co_finderCompareS(banana).rawValue, 0)
	}

	func testFinderCompareSSameStringIsOrderedSame() {
		let a: NSString = "same.txt"
		let b: NSString = "same.txt"
		XCTAssertEqual(a.co_finderCompareS(b), .orderedSame)
	}

	func testFinderCompareSHandlesLongJapanesePathsAndMixedUTF16Lengths() {
		let prefix = String(repeating: "表紙📚/か\u{3099}/", count: 800)
		for path in ["", "本/", prefix] {
			let a = (path + "第2巻/画像9.png") as NSString
			let b = (path + "第2巻/画像10.png") as NSString
			XCTAssertEqual(a.co_finderCompareS(b), .orderedAscending)
			XCTAssertEqual(b.co_finderCompareS(a), .orderedDescending)
			XCTAssertEqual(a.co_finderCompareS(a), .orderedSame)
			XCTAssertEqual(a.co_finderCompareS(""), .orderedDescending)
		}
		XCTAssertEqual(("か\u{3099}2" as NSString).co_finderCompareS("が10"), .orderedAscending)
		XCTAssertEqual(("" as NSString).co_finderCompareS(""), .orderedSame)
	}

	// MARK: - File dates

	func testFileDatesAreReadOncePerEntryAndTiesUseNaturalOrder() {
		let paths: [NSString] = ["本10", "本2", "本3", "不明10", "不明1"]
		var reads: [NSString] = []
		let sorted = ViewerFileSort.sortedPaths(paths) { path in
			reads.append(path)
			if path.hasPrefix("不明") { return nil }
			return Date(timeIntervalSince1970: path == "本3" ? 1 : 2)
		}
		XCTAssertEqual(reads, paths)
		XCTAssertEqual(sorted, ["不明1", "不明10", "本3", "本2", "本10"])
	}

	func testModificationDateKeepsFoundationPrecisionAndLinkResolution() throws {
		let manager = FileManager.default
		let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try manager.createDirectory(at: directory, withIntermediateDirectories: false)
		defer { try? manager.removeItem(at: directory) }
		func path(_ name: String) -> NSString { directory.appendingPathComponent(name).path as NSString }
		var paths: [NSString] = []
		for (i, nanos) in [0, 1, 55, 66, 120, 180, 250, 487_029_177, 999_999_999].enumerated() {
			let file = path("ページ\(10 - i).png")
			try Data().write(to: URL(fileURLWithPath: file as String))
			for seconds in [978_307_198, 1_690_000_000] {
				var times = Array(repeating: timespec(tv_sec: seconds, tv_nsec: nanos), count: 2)
				XCTAssertEqual(utimensat(AT_FDCWD, file.fileSystemRepresentation, &times, 0), 0)
				let expected = try manager.attributesOfItem(atPath: file.resolvingSymlinksInPath)[.modificationDate] as? Date
				XCTAssertEqual(ViewerFileSort.date(at: file, key: .modificationDate), expected)
			}
			paths.append(file)
		}
		for (name, target) in [("リンク.png", "ページ10.png"), ("二重.png", "リンク.png"), ("切れ.png", "不存在.png")] {
			try manager.createSymbolicLink(atPath: path(name) as String, withDestinationPath: target)
			paths.append(path(name))
		}
		paths.append(path("不存在.png"))
		for key in [FileAttributeKey.modificationDate, .creationDate] {
			func originalDate(_ file: NSString) -> Date? {
				(try? manager.attributesOfItem(atPath: file.resolvingSymlinksInPath))?[key] as? Date
			}
			for file in paths {
				XCTAssertEqual(ViewerFileSort.date(at: file, key: key), originalDate(file), "\(file)")
			}
			let expected = paths.sorted { a, b in
				let left = originalDate(a) ?? .distantPast
				let right = originalDate(b) ?? .distantPast
				return left == right ? a.co_finderCompareS(b) == .orderedAscending : left < right
			}
			XCTAssertEqual(ViewerFileSort.paths(paths, sortedByDate: key), expected)
		}
	}

	// MARK: - versionCompare:

	func testVersionCompareFinalReleaseIsAfterItsOwnBeta() {
		let final: NSString = "1.2"
		let beta: NSString = "1.2b17"
		XCTAssertEqual(final.co_versionCompare(beta), .orderedDescending)
		XCTAssertEqual(beta.co_versionCompare(final), .orderedAscending)
	}

	func testVersionCompareOrdersBetasByBetaNumber() {
		let beta14: NSString = "1.2b14"
		let beta17: NSString = "1.2b17"
		XCTAssertEqual(beta14.co_versionCompare(beta17), .orderedAscending)
		XCTAssertEqual(beta17.co_versionCompare(beta14), .orderedDescending)
	}

	func testVersionCompareOrdersDifferentMainVersions() {
		let v11: NSString = "1.1"
		let v12: NSString = "1.2"
		XCTAssertEqual(v11.co_versionCompare(v12), .orderedAscending)
	}

	func testVersionCompareSameVersionIsOrderedSame() {
		let a: NSString = "1.2b17"
		let b: NSString = "1.2b17"
		XCTAssertEqual(a.co_versionCompare(b), .orderedSame)
	}
}
