//
//  NSAttributedString_Adding.swift
//  cooViewer
//
//  Draws an attributed string with an optional pill-shaped background/border
//  behind it (used for the page-number/info-toast overlays), and computes
//  the total size including that padding.
//

import Cocoa

extension NSAttributedString {

	// Center the glyph outlines, since line height includes space for unused descenders.
	@objc(co_drawCenteredInRect:)
	func co_drawCentered(in frame: NSRect) {
		guard length > 0, let graphics = NSGraphicsContext.current else { return }
		if string.rangeOfCharacter(from: .newlines) != nil {
			draw(in: frame)
			return
		}
		let line = CTLineCreateWithAttributedString(self)
		let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
		let context = graphics.cgContext
		context.saveGState()
		defer { context.restoreGState() }
		context.clip(to: frame)
		(attribute(.shadow, at: 0, effectiveRange: nil) as? NSShadow)?.set()
		context.translateBy(x: frame.midX, y: frame.midY)
		if graphics.isFlipped {
			context.scaleBy(x: 1, y: -1)
		}
		context.textMatrix = .identity
		context.textPosition = CGPoint(x: -ink.midX, y: -ink.midY)
		CTLineDraw(line, context)
	}

	@objc(drawInRect:bg:border:)
	func co_draw(inRect rect: NSRect, bg: NSColor?, border: NSColor?) {
		guard bg != nil || border != nil else {
			draw(in: rect)
			return
		}
		drawPill(at: rect.origin, bg: bg, border: border, centerText: true)
	}

	private func drawPill(at origin: NSPoint, bg: NSColor?, border: NSColor?, centerText: Bool) {
		let tempRect = co_pillRect(at: origin)
		let bezier = NSBezierPath.co_bezierPathWithRectWithDoubleArc(tempRect)
		bezier.close()
		if let bg {
			bg.set()
			bezier.fill()
		}
		if let border {
			border.set()
			bezier.stroke()
		}
		if centerText {
			co_drawCentered(in: tempRect)
		} else {
			draw(at: NSPoint(x: tempRect.minX + floor(size().height / 2), y: tempRect.minY + 1))
		}
	}

	@objc(drawInRect:bg:)
	func co_draw(inRect rect: NSRect, bg: NSColor?) {
		co_draw(inRect: rect, bg: bg, border: nil)
	}

	@objc(drawAtPoint:bg:border:)
	func co_draw(atPoint pt: NSPoint, bg: NSColor?, border: NSColor?) {
		guard bg != nil || border != nil else {
			draw(at: pt)
			return
		}
		drawPill(at: pt, bg: bg, border: border, centerText: false)
	}

	@objc(drawAtPoint:bg:)
	func co_draw(atPoint pt: NSPoint, bg: NSColor?) {
		co_draw(atPoint: pt, bg: bg, border: nil)
	}

	func co_pillRect(at origin: NSPoint) -> NSRect {
		let text = size()
		let radius = floor(text.height / 2)
		return NSRect(x: origin.x + 1, y: origin.y + 1,
					  width: text.width + 2 * radius, height: text.height + 1)
	}

	@objc(sizeWithBG)
	func co_sizeWithBG() -> NSSize {
		let rad = CGFloat(Int(size().height / 2))
		return NSSize(width: rad + size().width + rad + 2, height: size().height + 4)
	}
}
