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
		let size = pageStringBackground(string, at: .zero).insetBy(dx: -1, dy: -1).size
		return pageRect(contentFrame, size: size, margin: margin, position: position)
	}

	private static func pageRect(_ contentFrame: NSRect, size: NSSize, margin: NSPoint, position: Int32) -> NSRect {
		var rect = NSRect(origin: .zero, size: size)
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

	@objc static var defaultPageBarFont: NSFont { .systemFont(ofSize: 14) }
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

	@objc(drawPageBarInRect:background:border:readColor:progress:fromLeft:)
	static func drawPageBar(in rect: NSRect, background: NSColor?, border: NSColor?, readColor: NSColor?,
							progress: CGFloat, fromLeft: Bool) {
		let inner = rect.insetBy(dx: 1, dy: 1)
		guard !inner.isEmpty else { return }
		let capsule = pageCapsule(inner)
		if colorShouldDraw(background) {
			background?.setFill()
			capsule.fill()
		}
		if colorShouldDraw(readColor) {
			let (read, _) = inner.divided(atDistance: rect.width * progress, from: fromLeft ? .minXEdge : .maxXEdge)
			NSGraphicsContext.saveGraphicsState()
			capsule.addClip()
			readColor?.setFill()
			read.fill(using: .sourceOver)
			NSGraphicsContext.restoreGraphicsState()
		}
		if colorShouldDraw(border) {
			border?.setStroke()
			capsule.stroke()
		}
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
		drawBackground(backgroundRect, background: background, border: border)
		string.co_drawCentered(in: backgroundRect)
	}

	private static func drawBackground(_ backgroundRect: NSRect, background: NSColor?, border: NSColor?) {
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
	}

	private static func colorShouldDraw(_ color: NSColor?) -> Bool {
		guard let color = color, !color.isEqual(NSColor.clear) else {
			return false
		}
		return color.alphaComponent > 0.0
	}
}

@objc final class ReadingFilterLabel: NSObject {
	@objc let rect: NSRect
	let page: NSAttributedString
	let condition: NSAttributedString?
	let markSize: CGFloat

	init(rect: NSRect, page: NSAttributedString, condition: NSAttributedString?, markSize: CGFloat) {
		self.rect = rect
		self.page = page
		self.condition = condition
		self.markSize = markSize
	}
}

extension ViewerAccessoryGeometry {
	@objc(filterLabelForPage:query:frame:margin:position:bar:)
	static func filterLabel(page: NSAttributedString, query: String, frame: NSRect,
							margin: NSPoint, position: Int32, bar: NSRect) -> ReadingFilterLabel? {
		guard page.length > 0, !query.isEmpty else { return nil }
		let attributes = page.attributes(at: 0, effectiveRange: nil)
		func line(_ value: String) -> NSAttributedString {
			NSAttributedString(string: value.components(separatedBy: .newlines).joined(separator: " "), attributes: attributes)
		}
		let original = pageStringLayoutRect(contentFrame: frame, string: page, margin: margin, position: position)
		let mark = min(16, floor(page.size().height))
		let padding = 2 * floor((original.height - 3) / 2) + 2
		var limit = frame.width - (placementIsCenter(position) ? 4 : margin.x + 4)
		// A separately placed bar must stay in its original slot.
		if !bar.isEmpty, original.minY < bar.maxY, original.maxY > bar.minY {
			let available = original.midX < bar.midX ? bar.minX - original.minX : original.maxX - bar.maxX
			let centered = 2 * (abs(frame.width / 2 - bar.midX) - bar.width / 2)
			limit = min(limit, (placementIsCenter(position) ? centered : available) - 2)
		}
		let budget = floor(limit) - padding - mark
		guard budget >= 0 else { return nil }
		let full = line(page.string)
		// Reserve the page number and filter before allocating space to file names.
		let number = line(page.string.components(separatedBy: " (").first ?? page.string)
		let room = budget - ceil(number.size().width) - 9
		var suffix: NSAttributedString?
		if room > 0 {
			let condition = line(query)
			if condition.size().width <= room { suffix = condition }
			else {
				var low = 1, high = min(query.count, Int(room))
				while low <= high {
					let n = (low + high) / 2
					let candidate = line(String(query.prefix(n)) + "…")
					if candidate.size().width <= room { suffix = candidate; low = n + 1 }
					else { high = n - 1 }
				}
			}
		}
		let visible = shortenedPage(full, width: budget - 4 - (suffix.map { $0.size().width + 4 } ?? 0), line: line)
		let leading = visible.length == 0 ? 0 : visible.size().width + 4
		let trailing = suffix.map { $0.size().width + 4 } ?? 0
		let size = NSSize(width: ceil(padding + leading + mark + trailing), height: original.height)
		return ReadingFilterLabel(rect: pageRect(frame, size: size, margin: margin, position: position),
								  page: visible, condition: suffix, markSize: mark)
	}

	private static func shortenedPage(_ full: NSAttributedString, width: CGFloat,
									  line: (String) -> NSAttributedString) -> NSAttributedString {
		if full.size().width <= width { return full }
		let value = full.string
		guard let split = value.range(of: " ("), value.hasSuffix(")") else { return line("") }
		let number = String(value[..<split.lowerBound])
		let names = String(value[split.upperBound...].dropLast())
		let parts = number.contains("-") ? names.components(separatedBy: " | ") : [names]
		// Give both sides the same character allowance, retaining short names in full.
		func candidate(_ count: Int) -> NSAttributedString {
			let labels = parts.map { name -> String in
				if name.count <= count { return name }
				return String(name.prefix((count + 1) / 2)) + "…" + String(name.suffix(count / 2))
			}
			return line(number + " (" + labels.joined(separator: " | ") + ")")
		}
		var best = line(number)
		if best.size().width > width { return line("") }
		var low = 0
		var high = parts.map { $0.count }.max() ?? 0
		while low <= high {
			let count = (low + high) / 2
			let text = candidate(count)
			if text.size().width <= width {
				best = text
				low = count + 1
			} else {
				high = count - 1
			}
		}
		return best
	}

	@objc(drawFilterLabel:color:background:border:)
	static func drawFilterLabel(_ label: ReadingFilterLabel, color: NSColor, background: NSColor?, border: NSColor?) {
		let capsule = label.rect.insetBy(dx: 1, dy: 1)
		drawBackground(capsule, background: background, border: border)
		var x = capsule.minX + floor((capsule.height - 1) / 2)
		func draw(_ text: NSAttributedString) {
			let width = text.size().width
			text.co_drawCentered(in: NSRect(x: x, y: capsule.minY, width: width, height: capsule.height))
			x += width + 4
		}
		if label.page.length > 0 { draw(label.page) }
		let size = label.markSize
		drawFilterMark(in: NSRect(x: x, y: capsule.midY - size / 2, width: size, height: size), color: color)
		x += size + 4
		if let condition = label.condition { draw(condition) }
	}

	@objc(filterMarkForBar:bounds:position:width:)
	static func filterMark(bar: NSRect, bounds: NSRect, position: Int32, width: CGFloat) -> NSRect {
		guard !bar.isEmpty else { return .zero }
		let size = min(16, max(12, bar.height))
		let left = bar.minX - width - 4
		let right = bar.maxX + 4
		let y = min(max(bounds.minY, bar.midY - size / 2), bounds.maxY - size)
		for x in placementIsRight(position) ? [left, right] : [right, left] {
			let rect = NSRect(x: x, y: y, width: width, height: size)
			if bounds.contains(rect) { return rect }
		}
		let outside = placementIsTop(position) ? bar.maxY + 2 : bar.minY - size - 2
		let rect = NSRect(x: bar.midX - width / 2, y: outside, width: width, height: size)
		return bounds.contains(rect) ? rect : .zero
	}

	@objc(drawFilterMarkInRect:color:)
	static func drawFilterMark(in rect: NSRect, color: NSColor) {
		guard !rect.isEmpty else { return }
		let unit = rect.width / 20
		let path = NSBezierPath(ovalIn: rect.insetBy(dx: unit, dy: unit))
		path.lineWidth = 1.75 * unit
		path.lineCapStyle = .round
		for row in 0...2 {
			let half = CGFloat(5 - row * 2) * unit
			let y = rect.midY + CGFloat(1 - row) * 3 * unit
			path.move(to: NSPoint(x: rect.midX - half, y: y))
			path.line(to: NSPoint(x: rect.midX + half, y: y))
		}
		color.setStroke()
		path.stroke()
	}
}
