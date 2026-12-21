//
//  ImageBufferCache.swift
//  cooViewer
//
//  A small ordered key->image store shared by -[Controller loadImage:]'s
//  per-page image cache and the composed-spread cache used by
//  -composeImage/-lookaheadAndCompose/-imageDisplayIfHasScreenCache.
//  Replaces the two NSMutableArray-of-NSDictionary caches Controller used
//  to maintain by hand, kept free of Controller state so it can be unit
//  tested directly.
//
//  A hit or a fresh decode moves the page to the end (LRU).
//

import AppKit

@objc final class ImageBufferCache: NSObject {

	// Thumbnail requests and lookahead share this cache. Even a hit updates the LRU order.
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

	@objc func insert(_ image: NSImage, forKey key: String) {
		lock.withLock {
			if let index = entries.firstIndex(where: { $0.key == key }) {
				entries.remove(at: index)
			}
			entries.append((key: key, image: image))
		}
	}

	@objc func trim(toCapacity capacity: Int) {
		lock.withLock {
			while entries.count > capacity {
				entries.removeFirst()
			}
		}
	}

	@objc func removeAll() {
		lock.withLock { entries.removeAll() }
	}
}
