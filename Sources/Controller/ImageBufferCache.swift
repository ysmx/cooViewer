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

	private var entries: [(key: String, image: NSImage)] = []

	@objc func image(forKey key: String) -> NSImage? {
		guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
		let entry = entries.remove(at: index)
		entries.append(entry)
		return entry.image
	}

	@objc func insert(_ image: NSImage, forKey key: String) {
		if let index = entries.firstIndex(where: { $0.key == key }) {
			entries.remove(at: index)
		}
		entries.append((key: key, image: image))
	}

	@objc func trim(toCapacity capacity: Int) {
		while entries.count > capacity {
			entries.removeFirst()
		}
	}

	@objc func removeAll() {
		entries.removeAll()
	}
}
