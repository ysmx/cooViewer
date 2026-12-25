//
//  ImageBufferCacheTests.swift
//  cooViewerTests
//

import XCTest

final class ImageBufferCacheTests: XCTestCase {

	private func image() -> NSImage {
		return NSImage(size: NSSize(width: 1, height: 1))
	}

	func testReturnsNilForAMissingKey() {
		let cache = ImageBufferCache()
		XCTAssertNil(cache.image(forKey: "a"))
	}

	func testReturnsTheStoredImageForAnExactKeyMatch() {
		let cache = ImageBufferCache()
		let img = image()
		cache.insert(img, forKey: "a")
		XCTAssertIdentical(cache.image(forKey: "a"), img)
	}

	func testInsertionEnforcesCapacityAndInvalidCapacityDiscardsReusableImages() {
		let cache = ImageBufferCache()
		cache.insert(image(), forKey: "a", capacity: 1)
		cache.insert(image(), forKey: "b", capacity: 1)
		XCTAssertNil(cache.image(forKey: "a"))
		XCTAssertNotNil(cache.image(forKey: "b"))
		cache.trim(toCapacity: -1)
		XCTAssertNil(cache.image(forKey: "b"))
	}

	func testTrimRemovesTheOldestEntriesFirst() {
		let cache = ImageBufferCache()
		let a = image(), b = image(), c = image()
		cache.insert(a, forKey: "a")
		cache.insert(b, forKey: "b")
		cache.insert(c, forKey: "c")
		cache.trim(toCapacity: 2)
		XCTAssertNil(cache.image(forKey: "a"))
		XCTAssertIdentical(cache.image(forKey: "b"), b)
		XCTAssertIdentical(cache.image(forKey: "c"), c)
	}

	func testHitTouchesTheEntryToTheEndSoItSurvivesATrim() {
		let cache = ImageBufferCache()
		let a = image(), b = image()
		cache.insert(a, forKey: "a")
		cache.insert(b, forKey: "b")
		_ = cache.image(forKey: "a")
		cache.trim(toCapacity: 1)
		XCTAssertIdentical(cache.image(forKey: "a"), a)
		XCTAssertNil(cache.image(forKey: "b"))
	}

	func testRereadingAPageReplacesTheOldImageWithoutEvictingItsNeighbor() {
		let cache = ImageBufferCache()
		let neighbor = image(), repaired = image()
		cache.insert(neighbor, forKey: "1")
		cache.insert(image(), forKey: "2")
		cache.insert(repaired, forKey: "2")
		XCTAssertIdentical(cache.image(forKey: "2"), repaired)
		cache.trim(toCapacity: 2)
		XCTAssertIdentical(cache.image(forKey: "1"), neighbor)
	}

	func testRemoveAllClearsEveryEntry() {
		let cache = ImageBufferCache()
		cache.insert(image(), forKey: "a")
		cache.removeAll()
		XCTAssertNil(cache.image(forKey: "a"))
	}

	func testTrimToACapacityAtOrAboveCountIsANoOp() {
		let cache = ImageBufferCache()
		let a = image()
		cache.insert(a, forKey: "a")
		cache.trim(toCapacity: 5)
		XCTAssertIdentical(cache.image(forKey: "a"), a)
	}

	func testThumbnailAndLookaheadCanTouchDifferentPagesConcurrently() {
		let cache = ImageBufferCache()
		let pages = [image(), image(), image(), image()]
		DispatchQueue.concurrentPerform(iterations: 2) { worker in
			for i in 0..<200 {
				let index = 2 * worker + i % 2
				let key = "\(index).png"
				cache.insert(pages[index], forKey: key)
				cache.trim(toCapacity: pages.count)
				XCTAssertIdentical(cache.image(forKey: key), pages[index])
			}
		}
		for (index, page) in pages.enumerated() {
			XCTAssertIdentical(cache.image(forKey: "\(index).png"), page)
		}
	}
}
