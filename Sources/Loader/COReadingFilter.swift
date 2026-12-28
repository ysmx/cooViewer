import Foundation

/// Immutable original order and a mapping between page numbers. A hidden anchor
/// belongs to the original order, even when the displayed sequence is empty.
@objcMembers final class COReadingFilter: NSObject {
    let matches: [String: NSNumber]
    let query: String
    let matchCount: Int
    let unknown: Int
    var displayCount: Int { indexes.count }
    var anchor = 0
    var gridAnchor = -1
    func insertionIndex(_ index: Int) -> Int {
        var low = 0, high = indexes.count
        while low < high {
            let mid = (low + high) / 2
            if indexes[mid] < index { low = mid + 1 } else { high = mid }
        }
        return low
    }

    @objc(anchorForDisplayIndex:)
    func anchor(forDisplayIndex index: Int) -> Int {
        indexes.indices.contains(index) && nearest(anchor) != index ? indexes[index] : anchor
    }
    let source: [String]
    let paths: [String]
    private let indexes: [Int]
    private let inverse: [Int: Int]

    @objc(initWithQuery:source:matches:)
    init(query: String, source: [String], matches: [String: NSNumber]) {
        self.matches = matches
        self.query = query
        self.source = source
        let kept = source.indices.filter { (matches[source[$0]]?.intValue ?? 0) > 0 }
        indexes = kept
        paths = kept.map { source[$0] }
        inverse = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
        matchCount = paths.filter { matches[$0]?.intValue == 1 }.count
        unknown = source.filter { matches[$0]?.intValue == -1 }.count
    }

    @objc(originalIndex:) func original(_ index: Int) -> Int {
        indexes.indices.contains(index) ? indexes[index] : index
    }

    @objc(displayIndex:) func display(_ index: Int) -> Int { inverse[index] ?? -1 }

    @objc(nearestIndex:) func nearest(_ index: Int) -> Int {
        inverse[index] ?? min(insertionIndex(index), indexes.count - 1)
    }

    @objc(visibleMarks:) func visibleMarks(_ marks: [String]) -> [String] {
        marks.compactMap { mark in
            let pair = mark.split(separator: "-").compactMap { Int($0) }
            guard let first = pair.first, let start = inverse[first - 1] else { return nil }
            if pair.count == 1 { return String(start + 1) }
            return inverse[pair[1] - 1] == start + 1 ? "\(start + 1)-\(start + 2)" : nil
        }
    }

    private func page(_ mark: [String: Any]) -> Int {
        (mark["page"] as? Int) ?? Int(mark["page"] as? String ?? "") ?? 0
    }

    @objc(visibleBookmarks:) func visibleBookmarks(_ bookmarks: [[String: Any]]) -> [[String: Any]] {
        bookmarks.compactMap { bookmark in
            guard let position = inverse[page(bookmark) - 1] else { return nil }
            var result = bookmark
            result["page"] = String(position + 1)
            return result
        }
    }

    @objc(mergedBookmarks:original:) func merged(_ bookmarks: [[String: Any]], original: [[String: Any]]) -> [[String: Any]] {
        let hidden = original.filter { inverse[page($0) - 1] == nil }
        return (hidden + bookmarks.map { bookmark in
            var result = bookmark
            result["page"] = String(self.original(page(bookmark) - 1) + 1)
            return result
        }).sorted { page($0) < page($1) }
    }
}
