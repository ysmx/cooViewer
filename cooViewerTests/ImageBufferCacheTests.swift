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

extension ImageBufferCacheTests {
	func testBudgetScalesWithRAMButHasAnUpperBound() {
		let mib = 1024 * 1024
		for (ram, expected) in [(8, 128), (16, 256), (64, 384)] {
			let bytes = UInt64(ram * 1024 * mib)
			XCTAssertEqual(ImageMemoryBudget.originals.limit(physicalMemory: bytes), expected * mib)
			XCTAssertEqual(ImageMemoryBudget.thumbnails.limit(physicalMemory: bytes), expected * mib / 4)
		}
	}

	func testPressureTrimsThenSuspendsAndRecovers() {
		let cache = ImageLRU<String, Int>(budget: 16, countLimit: 4)
		cache.insert(1, key: "a", cost: 4)
		cache.insert(2, key: "b", cost: 8)
		XCTAssertEqual(cache.value(for: "a"), 1)
		cache.adjust(to: .warning)
		XCTAssertNil(cache.value(for: "b"))
		XCTAssertEqual(cache.value(for: "a"), 1)
		cache.adjust(to: .critical)
		XCTAssertNil(cache.value(for: "a"))
		cache.insert(3, key: "c", cost: 1)
		XCTAssertNil(cache.value(for: "c"))
		cache.adjust(to: .normal)
		cache.insert(4, key: "d", cost: 16)
		XCTAssertEqual(cache.value(for: "d"), 4)
	}

	func testByteBudgetAccountsForReplacementAndOversizedItems() {
		let cache = ImageLRU<String, Int>(budget: 16, countLimit: 8)
		cache.insert(1, key: "a", cost: 8)
		cache.insert(2, key: "b", cost: 7)
		cache.insert(3, key: "a", cost: 9)
		XCTAssertEqual(cache.value(for: "b"), 2)
		cache.insert(4, key: "c", cost: 2)
		XCTAssertNil(cache.value(for: "a"))
		cache.insert(5, key: "b", cost: 17)
		XCTAssertNil(cache.value(for: "b"))
		XCTAssertEqual(cache.value(for: "c"), 4)
	}

	func testBitmapCostIncludesRowPaddingRegardlessOfDisplaySize() throws {
		let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 20, pixelsHigh: 16,
			bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
			colorSpaceName: .deviceRGB, bytesPerRow: 96, bitsPerPixel: 32))
		let image = NSImage(size: NSSize(width: 10, height: 8))
		image.addRepresentation(bitmap)
		XCTAssertEqual(ImageMemoryBudget.cost(of: image), 96 * 16)
	}
}
