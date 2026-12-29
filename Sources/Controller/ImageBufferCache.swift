import AppKit

// Reusable pages are independent of the displayed images and in-flight reads.
// At 8 GiB allow 128 MiB of originals and 32 MiB of thumbnails. Cap growth
// on larger Macs, and bound metadata and linear lookup even for tiny images.
enum ImageMemoryBudget {
	case originals, thumbnails

	func limit(physicalMemory: UInt64) -> Int {
		let originals = Int(min(physicalMemory / 64, 384 * 1024 * 1024))
		return self == .originals ? originals : originals / 4
	}

	var countLimit: Int { self == .originals ? 128 : 512 }

	// Use pixel dimensions, not the point size assigned by the thumbnail grid.
	// Don't force a decode or create a new bitmap just to measure a cache entry.
	static func cost(of image: NSImage) -> Int {
		var bytes = 0.0
		for rep in image.representations {
			let row = max(Double(rep.pixelsWide) * 4, Double((rep as? NSBitmapImageRep)?.bytesPerRow ?? 0))
			bytes += row * Double(max(0, rep.pixelsHigh))
		}
		if bytes <= 0 { bytes = image.size.width * image.size.height * 4 }
		guard bytes.isFinite, bytes < Double(Int.max) else { return .max }
		return max(1, Int(bytes.rounded(.up)))
	}
}

// A hit refreshes LRU order. The pressure handler and all readers share the
// same lock so a late prefetch cannot refill a cache under critical pressure.
final class ImageLRU<Key: Equatable, Value>: @unchecked Sendable {
	private let lock = NSLock()
	private var entries: [(key: Key, value: Value, cost: Int)] = []
	private var used = 0
	private let budget: Int
	private let countLimit: Int
	private var limit: Int
	private let pressure: DispatchSourceMemoryPressure?

	init(budget: Int, countLimit: Int, monitorPressure: Bool = false) {
		self.budget = budget
		self.limit = budget
		self.countLimit = countLimit
		pressure = monitorPressure ? DispatchSource.makeMemoryPressureSource(
			eventMask: [.normal, .warning, .critical], queue: .main) : nil
		pressure?.setEventHandler { [weak self] in
			guard let self, let event = self.pressure?.data else { return }
			self.adjust(to: event)
		}
		pressure?.resume()
	}

	deinit { pressure?.cancel() }

	func adjust(to event: DispatchSource.MemoryPressureEvent) {
		lock.withLock {
			if event.contains(.critical) { limit = 0 }
			else if event.contains(.warning) { limit = budget / 4 }
			else if event.contains(.normal) { limit = budget }
			trimLocked(to: countLimit)
		}
	}

	func value(for key: Key) -> Value? {
		lock.withLock {
			guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
			let entry = entries.remove(at: index)
			entries.append(entry)
			return entry.value
		}
	}

	func insert(_ value: Value, key: Key, cost: Int, capacity: Int = .max) {
		lock.withLock {
			if let index = entries.firstIndex(where: { $0.key == key }) {
				used -= entries.remove(at: index).cost
			}
			guard cost <= limit else { return }
			entries.append((key, value, cost))
			used += cost
			trimLocked(to: min(capacity, countLimit))
		}
	}

	func trim(to capacity: Int) {
		lock.withLock { trimLocked(to: capacity) }
	}

	private func trimLocked(to capacity: Int) {
		var excess = 0
		while entries.count - excess > max(0, capacity) || used > limit {
			used -= entries[excess].cost
			excess += 1
		}
		if excess > 0 { entries.removeFirst(excess) }
	}
}

@objc final class ImageBufferCache: NSObject, @unchecked Sendable {
	private let storage: ImageLRU<String, NSImage>
	private let countOnly: Bool

	override convenience init() { self.init(countOnly: false) }

	// Legacy composed screens still have an explicit count preference.
	@objc init(countOnly: Bool) {
		self.countOnly = countOnly
		let policy = ImageMemoryBudget.originals
		storage = ImageLRU(budget: countOnly ? .max : policy.limit(physicalMemory: ProcessInfo.processInfo.physicalMemory),
			countLimit: countOnly ? .max : policy.countLimit, monitorPressure: !countOnly)
	}

	@objc func image(forKey key: String) -> NSImage? { storage.value(for: key) }

	@objc func insert(_ image: NSImage, forKey key: String, capacity: Int = .max) {
		storage.insert(image, key: key, cost: countOnly ? 0 : ImageMemoryBudget.cost(of: image), capacity: capacity)
	}

	@objc func trim(toCapacity capacity: Int) { storage.trim(to: capacity) }
	@objc func removeAll() { storage.trim(to: 0) }
}

@objc final class ThumbnailBufferCache: NSObject {
	private struct Key: Equatable {
		let item: String
		let cellSize: NSSize
		let scale: CGFloat
	}

	private let storage = ImageLRU<Key, NSObject>(
		budget: ImageMemoryBudget.thumbnails.limit(physicalMemory: ProcessInfo.processInfo.physicalMemory),
		countLimit: ImageMemoryBudget.thumbnails.countLimit, monitorPressure: true)

	// Keep the page's file and cover versions together with its bitmap.
	@objc func page(for item: String, cellSize: NSSize, scale: CGFloat) -> NSObject? {
		storage.value(for: Key(item: item, cellSize: cellSize, scale: scale))
	}

	@objc func insert(_ page: NSObject, bitmap: NSImage, item: String, cellSize: NSSize, scale: CGFloat) {
		storage.insert(page, key: Key(item: item, cellSize: cellSize, scale: scale), cost: ImageMemoryBudget.cost(of: bitmap))
	}

	@objc func removeAll() { storage.trim(to: 0) }
}
