//
//  ViewerSpreadDrawRects.swift
//  cooViewer
//
//  drawRect1/2 follow reading order before rotation. fRect and sRect
//  track the original left and right pages on screen for drawing,
//  hit testing, link detection and the loupe.
//

import AppKit

@objc final class ViewerSpreadDrawRects: NSObject {

	@objc let fRect: NSRect
	@objc let sRect: NSRect
	@objc let drawRect1: NSRect
	@objc let drawRect2: NSRect

	private init(fRect: NSRect, sRect: NSRect, drawRect1: NSRect, drawRect2: NSRect) {
		self.fRect = fRect
		self.sRect = sRect
		self.drawRect1 = drawRect1
		self.drawRect2 = drawRect2
	}

	@objc(assignForRotateMode:readFromLeft:widthValue1:heightValue1:widthValue2:heightValue2:center1:center2:x:)
	static func assign(rotateMode: Int32, readFromLeft: Bool, widthValue1: Int32, heightValue1: Int32, widthValue2: Int32, heightValue2: Int32, center1: Int32, center2: Int32, x: Int32) -> ViewerSpreadDrawRects {
		let w1 = CGFloat(widthValue1)
		let h1 = CGFloat(heightValue1)
		let w2 = CGFloat(widthValue2)
		let h2 = CGFloat(heightValue2)
		let c1 = CGFloat(center1)
		let c2 = CGFloat(center2)
		let xf = CGFloat(x)

		let drawRect1: NSRect
		let drawRect2: NSRect
		if readFromLeft {
			drawRect1 = NSRect(x: xf, y: c1, width: w1, height: h1)
			drawRect2 = NSRect(x: xf + w1, y: c2, width: w2, height: h2)
		} else {
			drawRect1 = NSRect(x: xf + w2, y: c1, width: w1, height: h1)
			drawRect2 = NSRect(x: xf, y: c2, width: w2, height: h2)
		}

		func screenRect(_ page: NSRect) -> NSRect {
			// Reflect around the spread's center before swapping the axes.
			let reversed = rotateMode == 2 || rotateMode == 3
			let along = reversed ? 2 * xf + w1 + w2 - page.maxX : page.minX
			if rotateMode == 1 || rotateMode == 3 {
				return NSRect(x: page.minY, y: along, width: page.height, height: page.width)
			}
			return NSRect(x: along, y: page.minY, width: page.width, height: page.height)
		}
		let left = readFromLeft ? drawRect1 : drawRect2
		let right = readFromLeft ? drawRect2 : drawRect1
		return ViewerSpreadDrawRects(fRect: screenRect(left), sRect: screenRect(right),
									 drawRect1: drawRect1, drawRect2: drawRect2)
	}
}
