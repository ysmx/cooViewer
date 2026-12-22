//
//  ViewerThumbnailGridStep.swift
//  cooViewer
//
//  Thumbnails fill each row in reading order. Paging back reverses both
//  axes. The position keys always follow the physical rows and columns.
//

import Foundation

@objc final class ViewerThumbnailGridStep: NSObject {

	@objc let column: Int32
	@objc let row: Int32
	@objc let done: Bool

	private init(column: Int32, row: Int32, done: Bool) {
		self.column = column
		self.row = row
		self.done = done
		super.init()
	}

	/// The cell position after `(column, row)` in a `columns x rows`
	/// matrix, walking in the direction given by `(back, readFromLeft)`.
	/// `done` is true when the walk stepped past the grid's last (or,
	/// going back, first) row - the returned column/row then hold the
	/// wrapped values the original code computed before its bounds check.
	@objc(stepAfterColumn:row:columns:rows:back:readFromLeft:)
	static func step(afterColumn column: Int32, row: Int32, columns: Int32, rows: Int32, back: Bool, readFromLeft: Bool) -> ViewerThumbnailGridStep {
		let columnStep: Int32 = (readFromLeft != back) ? 1 : -1
		var newColumn = column + columnStep
		var newRow = row
		if newColumn < 0 || newColumn == columns {
			newRow += back ? -1 : 1
			newColumn = columnStep > 0 ? 0 : columns - 1
			if newRow < 0 || newRow == rows {
				return ViewerThumbnailGridStep(column: newColumn, row: newRow, done: true)
			}
		}
		return ViewerThumbnailGridStep(column: newColumn, row: newRow, done: false)
	}
}

@objc final class ViewerThumbnailKeys: NSObject {
	/// Input slots follow reading order. Values are physical, row-major matrix indices.
	/// Partial backward fills can start in the middle of the last row.
	@objc(positionsWithColumns:rows:first:count:current:readFromLeft:)
	static func positions(columns: Int, rows: Int, first: Int, count: Int,
						  current: Int, readFromLeft: Bool) -> [String: Int] {
		guard columns > 0, rows > 0, first >= 0, count > 0, first < columns * rows else { return [:] }
		let end = min(columns * rows, first + count)
		let anchor = (first..<end).contains(current) ? current : first
		let width = min(columns, 4)
		let start = min(max(0, anchor % columns - 1), columns - width)
		let left = readFromLeft ? start : columns - start - width
		let top = min(anchor / columns, max(0, (end - 1) / columns - 1))
		let upper: [String], lower: [String]
		switch width {
		case 1: upper = ["u"]; lower = ["j"]
		case 2: upper = ["y", "i"]; lower = ["h", "k"]
		default: upper = ["y", "u", "i", "o"]; lower = ["h", "j", "k", "l"]
		}
		var positions: [String: Int] = [:]
		for row in top..<min(rows, top + 2) {
			let keys = row == top && rows > 1 ? upper : lower
			for column in left..<(left + width) {
				let slot = row * columns + (readFromLeft ? column : columns - 1 - column)
				if (first..<end).contains(slot) {
					positions[keys[column - left]] = row * columns + column
				}
			}
		}
		return positions
	}
}
