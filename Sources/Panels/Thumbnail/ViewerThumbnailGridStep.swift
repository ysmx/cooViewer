//
//  ViewerThumbnailGridStep.swift
//  cooViewer
//
//  Thumbnails fill each row in reading order. Paging back reverses both
//  axes. The position keys always follow the physical rows and columns.
//

import Foundation
import Carbon.HIToolbox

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
	/// Input slots follow reading order. Keys are physical key codes and
	/// values are physical, row-major matrix indices.
	/// Partial backward fills can start in the middle of the last row.
	@objc(positionsWithColumns:rows:first:count:current:readFromLeft:)
	static func positions(columns: Int, rows: Int, first: Int, count: Int,
						  current: Int, readFromLeft: Bool) -> [Int: Int] {
		guard (1...5).contains(columns), (1...3).contains(rows), first >= 0,
			  first < columns * rows, count > 0 else { return [:] }
		let end = first + min(count, columns * rows - first)
		let fingers = [[2], [1, 3], [1, 2, 3], [0, 1, 2, 3], [0, 1, 2, 3, 4]][columns - 1]
		let codes = [
			[kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P],
			[kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon],
			[kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash],
		]
		var positions: [Int: Int] = [:]
		for row in 0..<rows {
			let keys = codes[rows == 1 ? 1 : row]
			for column in 0..<columns {
				let slot = row * columns + (readFromLeft ? column : columns - 1 - column)
				if (first..<end).contains(slot) {
					positions[keys[fingers[column]]] = row * columns + column
				}
			}
		}
		return positions
	}
}
