//
//  ViewerThumbnailGrid.swift
//  cooViewer
//

import Foundation
import Carbon.HIToolbox

@objc final class ViewerThumbnailGrid: NSObject {
	/// Slots are always in reading order, starting at the top of the matrix.
	@objc(indexForSlot:columns:readFromLeft:)
	static func index(forSlot slot: Int, columns: Int, readFromLeft: Bool) -> Int {
		let (row, offset) = slot.quotientAndRemainder(dividingBy: columns)
		return row * columns + (readFromLeft ? offset : columns - 1 - offset)
	}

	/// Physical key codes map to the same row-major indices as the cells.
	@objc(positionsWithColumns:rows:count:readFromLeft:)
	static func positions(columns: Int, rows: Int, count: Int, readFromLeft: Bool) -> [Int: Int] {
		guard (1...5).contains(columns), (1...3).contains(rows), count > 0 else { return [:] }
		let fingers = [[2], [1, 3], [1, 2, 3], [0, 1, 2, 3], [0, 1, 2, 3, 4]][columns - 1]
		let codes = [
			[kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P],
			[kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon],
			[kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash],
		]
		var positions: [Int: Int] = [:]
		for slot in 0..<min(count, rows * columns) {
			let cell = index(forSlot: slot, columns: columns, readFromLeft: readFromLeft)
			let keys = codes[rows == 1 ? 1 : cell / columns]
			positions[keys[fingers[cell % columns]]] = cell
		}
		return positions
	}
}
