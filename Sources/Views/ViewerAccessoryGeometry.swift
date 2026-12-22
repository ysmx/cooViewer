//
//  ViewerAccessoryGeometry.swift
//  cooViewer
//
//  Pure layout/geometry helpers used by AccessoryView/AccessorySettingView,
//  kept free of any view-hierarchy state so they can be unit tested
//  directly. Swift port of the former AccessoryGeometry.h/.m.
//
//  Placement is passed around as a plain Int32 (matching the original's
//  raw int, and AccessoryView/AccessorySettingView's own pageBarPosition/
//  pageStringPosition ivars) rather than a Swift enum, since some call
//  sites switch on it with plain integer case labels.
//

import AppKit

@objc final class ViewerAccessoryGeometry: NSObject {

	@objc static let placementTopLeft: Int32 = 0
	@objc static let placementTopRight: Int32 = 1
	@objc static let placementBottomLeft: Int32 = 2
	@objc static let placementBottomRight: Int32 = 3
	@objc static let placementTopCenter: Int32 = 4
	@objc static let placementBottomCenter: Int32 = 5

	@objc static func intRect(_ aRect: NSRect) -> NSRect {
		var rect = aRect
		rect.origin.x = CGFloat(Int32(rect.origin.x + 0.5))
		rect.origin.y = CGFloat(Int32(rect.origin.y + 0.5))
		rect.size.width = CGFloat(Int32(rect.size.width + 0.5))
		rect.size.height = CGFloat(Int32(rect.size.height + 0.5))
		return rect
	}

	@objc static func placementIsTop(_ placement: Int32) -> Bool {
		return placement == placementTopLeft || placement == placementTopRight || placement == placementTopCenter
	}

	@objc static func placementIsRight(_ placement: Int32) -> Bool {
		return placement == placementTopRight || placement == placementBottomRight
	}

	@objc static func placementIsCenter(_ placement: Int32) -> Bool {
		return placement == placementTopCenter || placement == placementBottomCenter
	}

	@objc static func pageBarLayoutRect(contentFrame: NSRect, margin: NSPoint, widthValue: CGFloat, heightValue: CGFloat, position: Int32) -> NSRect {
		let width = widthValue + 1
		let height = heightValue + 1
		var rect: NSRect
		switch position {
		case placementTopLeft:
			rect = NSRect(x: contentFrame.origin.x + margin.x + 2,
						  y: contentFrame.size.height - height - margin.y - 3,
						  width: width, height: height)
		case placementTopRight:
			rect = NSRect(x: contentFrame.origin.x + contentFrame.size.width - width - margin.x - 3,
						  y: contentFrame.origin.y - height + contentFrame.size.height - margin.y - 3,
						  width: width, height: height)
		case placementBottomLeft:
			rect = NSRect(x: contentFrame.origin.x + margin.x + 2,
						  y: contentFrame.origin.y + margin.y + 2,
						  width: width, height: height)
		case placementBottomRight:
			rect = NSRect(x: contentFrame.origin.x + contentFrame.size.width - width - margin.x - 3,
						  y: contentFrame.origin.y + margin.y + 2,
						  width: width, height: height)
		case placementTopCenter:
			rect = NSRect(x: contentFrame.origin.x + (contentFrame.size.width - width) / 2,
						  y: contentFrame.size.height - height - margin.y - 3,
						  width: width, height: height)
		case placementBottomCenter:
			rect = NSRect(x: contentFrame.origin.x + (contentFrame.size.width - width) / 2,
						  y: contentFrame.origin.y + margin.y + 2,
						  width: width, height: height)
		default:
			rect = NSRect(x: 0, y: 0, width: width, height: height)
		}
		return intRect(rect)
	}

	@objc static func pageStringLayoutRect(contentFrame: NSRect, string: NSAttributedString?, margin: NSPoint, position: Int32) -> NSRect {
		guard let string = string else { return .zero }
		var rect = pageStringBackground(string, at: .zero).insetBy(dx: -1, dy: -1)
		switch position {
		case placementTopLeft:
			rect.origin.x = margin.x + 2
			rect.origin.y = contentFrame.size.height - rect.size.height - margin.y
		case placementTopRight:
			rect.origin.x = contentFrame.size.width - rect.size.width - margin.x - 2
			rect.origin.y = contentFrame.size.height - rect.size.height - margin.y
		case placementBottomLeft:
			rect.origin.x = margin.x + 2
			rect.origin.y = 17 + margin.y + 2
		case placementBottomRight:
			rect.origin.x = contentFrame.size.width - rect.size.width - margin.x - 2
			rect.origin.y = 17 + margin.y + 2
		case placementTopCenter:
			rect.origin.x = (contentFrame.size.width - rect.size.width) / 2
			rect.origin.y = contentFrame.size.height - rect.size.height - margin.y
		case placementBottomCenter:
			rect.origin.x = (contentFrame.size.width - rect.size.width) / 2
			rect.origin.y = 17 + margin.y + 2
		default:
			break
		}
		return intRect(rect)
	}

	@objc static var defaultPageNumberFont: NSFont { .controlContentFont(ofSize: 11) }

	// Preserve the destination first. Truncate on character boundaries, including emoji.
	@objc(hierarchyNoticeWithNames:attributes:width:)
	static func hierarchyNotice(names: [String], attributes: [NSAttributedString.Key: Any], width: CGFloat) -> String? {
		func fits(_ text: String) -> Bool {
			NSAttributedString(string: text, attributes: attributes).co_sizeWithBG().width + 5 <= width
		}
		guard let leaf = names.last, !leaf.isEmpty else { return nil }
		let separator = "  /  "
		if fits(leaf) {
			var result = leaf
			for ancestor in names.dropLast().reversed() {
				let next = ancestor + separator + result
				if !fits(next) {
					let shorter = "…" + separator + result
					return fits(shorter) ? shorter : result
				}
				result = next
			}
			return result
		}
		for length in stride(from: leaf.count - 1, through: 2, by: -1) {
			let text = leaf.prefix((length + 1) / 2) + "…" + leaf.suffix(length / 2)
			if fits(String(text)) { return String(text) }
		}
		return nil
	}

	private static func pageStringBackground(_ string: NSAttributedString, at point: NSPoint) -> NSRect {
		let pill = string.co_pillRect(at: point)
		return NSRect(origin: pill.origin, size: NSSize(width: ceil(pill.width), height: ceil(pill.height)))
	}

	@objc static func pageCapsule(_ rect: NSRect) -> NSBezierPath {
		let radius = rect.height / 2
		let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
		path.lineWidth = NSBezierPath.co_capsuleLineWidth
		return path
	}

	private static func borderOutset(_ border: NSColor?) -> CGFloat {
		colorShouldDraw(border) ? NSBezierPath.co_capsuleLineWidth / 2 : 0
	}

	@objc static func pageStringOuterRect(_ string: NSAttributedString, at point: NSPoint, border: NSColor?) -> NSRect {
		let outset = borderOutset(border)
		return pageStringBackground(string, at: point).insetBy(dx: -outset, dy: -outset)
	}

	@objc static func alignedPageBar(_ bar: NSRect, with outer: NSRect, border: NSColor?, position: Int32) -> NSRect {
		// Measure the gap between painted edges, including the visible half of each stroke.
		let inset = 1 - borderOutset(border)
		let gap: CGFloat = 4
		var result = bar
		if placementIsCenter(position) {
			result.origin.x = outer.midX - bar.width / 2
		} else if placementIsRight(position) {
			result.origin.x = outer.maxX - bar.width + inset
		} else {
			result.origin.x = outer.minX - inset
		}
		result.origin.y = placementIsTop(position) ? outer.minY - gap - bar.height + inset : outer.maxY + gap - inset
		return result
	}

	@objc static func drawPageString(_ string: NSAttributedString?, atPoint point: NSPoint, background: NSColor?, border: NSColor?) {
		guard let string = string else {
			return
		}
		let backgroundRect = pageStringBackground(string, at: point)
		let drawBG = colorShouldDraw(background)
		let drawBorder = colorShouldDraw(border)

		if drawBG || drawBorder {
			let bezier = pageCapsule(backgroundRect)
			if drawBG {
				background?.set()
				bezier.fill()
			}
			if drawBorder {
				border?.set()
				bezier.stroke()
			}
		}
		string.co_drawCentered(in: backgroundRect)
	}

	private static func colorShouldDraw(_ color: NSColor?) -> Bool {
		guard let color = color, !color.isEqual(NSColor.clear) else {
			return false
		}
		return color.alphaComponent > 0.0
	}
}
