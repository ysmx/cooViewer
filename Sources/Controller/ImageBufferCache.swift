//
//  ImageBufferCache.swift
//  cooViewer
//
//  An ordered key-to-image store for original pages and composed spreads.
//  Replaces the two NSMutableArray-of-NSDictionary caches Controller used
//  to maintain by hand, kept free of Controller state so it can be unit
//  tested directly.
//
//  A hit or a fresh decode moves the page to the end (LRU).
//

import AppKit

// All access to entries is locked. The cache only retains the images and never mutates them.
@objc final class ImageBufferCache: NSObject, @unchecked Sendable {

	// Even a hit updates the LRU order.
	private let lock = NSLock()
	private var entries: [(key: String, image: NSImage)] = []

	@objc func image(forKey key: String) -> NSImage? {
		lock.withLock {
			guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
			let entry = entries.remove(at: index)
			entries.append(entry)
			return entry.image
		}
	}

	@objc func insert(_ image: NSImage, forKey key: String, capacity: Int = .max) {
		lock.withLock {
			if let index = entries.firstIndex(where: { $0.key == key }) {
				entries.remove(at: index)
			}
			entries.append((key: key, image: image))
			trimLocked(to: capacity)
		}
	}

	@objc func trim(toCapacity capacity: Int) {
		lock.withLock { trimLocked(to: capacity) }
	}

	private func trimLocked(to capacity: Int) {
		let excess = entries.count - max(0, capacity)
		if excess > 0 { entries.removeFirst(excess) }
	}

	@objc func removeAll() {
		lock.withLock { entries.removeAll() }
	}
}
