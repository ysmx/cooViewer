//
//  ViewerAccessoryGeometryTests.swift
//  cooViewerTests
//

import AppKit
import XCTest

final class ViewerAccessoryGeometryTests: XCTestCase {

	func testHierarchyFitsKeepingTheLastComponentAndWholeCharacters() {
		let attributes: [NSAttributedString.Key: Any] = [.font: ViewerAccessoryGeometry.defaultPageNumberFont]
		let path = ["作品集", "海辺の旅", "取材写真"]
		XCTAssertEqual(ViewerAccessoryGeometry.hierarchyNotice(names: path, attributes: attributes, width: 400),
					   "作品集  /  海辺の旅  /  取材写真")
		for width: CGFloat in [92, 118, 143] {
			let label = ViewerAccessoryGeometry.hierarchyNotice(names: path, attributes: attributes, width: width)
			XCTAssertTrue(label?.hasSuffix("取材写真") == true)
		}
		let leaf = String(repeating: "👩🏽‍🎨", count: 24) + "終"
		let label = ViewerAccessoryGeometry.hierarchyNotice(names: [leaf], attributes: attributes, width: 120) ?? ""
		XCTAssertTrue(label.hasPrefix("👩🏽‍🎨"))
		XCTAssertTrue(label.hasSuffix("終"))
		XCTAssertTrue(label.contains("…"))
		XCTAssertLessThan(NSAttributedString(string: label, attributes: attributes).co_sizeWithBG().width, 120)
		XCTAssertNil(ViewerAccessoryGeometry.hierarchyNotice(names: path, attributes: attributes, width: 4))
	}

	func testAllPlacementsInsetBothPageNumberAndStandaloneBar() {
		let frame = NSRect(x: 0, y: 0, width: 528, height: 364)
		let text = NSAttributedString(string: "#1/42", attributes: [.font: ViewerAccessoryGeometry.defaultPageNumberFont])
		for position in [ViewerAccessoryGeometry.placementTopLeft, ViewerAccessoryGeometry.placementTopCenter,
						 ViewerAccessoryGeometry.placementTopRight, ViewerAccessoryGeometry.placementBottomLeft,
						 ViewerAccessoryGeometry.placementBottomCenter, ViewerAccessoryGeometry.placementBottomRight] {
			for margin in [NSPoint.zero, NSPoint(x: 3, y: 5)] {
				let number = ViewerAccessoryGeometry.pageStringLayoutRect(contentFrame: frame, string: text,
					margin: margin, position: position)
				let bar = ViewerAccessoryGeometry.pageBarLayoutRect(contentFrame: frame, margin: margin,
					widthValue: 200, heightValue: 15, position: position)
				for rect in [number, bar] {
					let verticalInset = ViewerAccessoryGeometry.placementIsTop(position) ? frame.maxY - rect.maxY : rect.minY - frame.minY
					XCTAssertEqual(verticalInset, 9 + margin.y)
					if position == ViewerAccessoryGeometry.placementTopLeft || position == ViewerAccessoryGeometry.placementBottomLeft {
						XCTAssertEqual(rect.minX, 9 + margin.x)
					} else if ViewerAccessoryGeometry.placementIsRight(position) {
						XCTAssertEqual(frame.maxX - rect.maxX, 9 + margin.x)
					} else {
						XCTAssertEqual(rect.midX, frame.midX, accuracy: 0.5)
					}
				}
			}
		}
	}

	func testPageBarLayoutRectTopCenterIsHorizontallyCentered() {
		let contentFrame = NSRect(x: 0, y: 0, width: 400, height: 300)
		let rect = ViewerAccessoryGeometry.pageBarLayoutRect(
			contentFrame: contentFrame, margin: NSPoint(x: 0, y: 0),
			widthValue: 100, heightValue: 20, position: ViewerAccessoryGeometry.placementTopCenter)
		XCTAssertEqual(rect.midX, contentFrame.midX, accuracy: 1.0)
		XCTAssertTrue(ViewerAccessoryGeometry.placementIsTop(ViewerAccessoryGeometry.placementTopCenter))
		XCTAssertTrue(ViewerAccessoryGeometry.placementIsCenter(ViewerAccessoryGeometry.placementTopCenter))
		XCTAssertFalse(ViewerAccessoryGeometry.placementIsRight(ViewerAccessoryGeometry.placementTopCenter))
	}

	func testPageBarLayoutRectAllSixPlacementsStayWithinContentFrame() {
		let contentFrame = NSRect(x: 0, y: 0, width: 400, height: 300)
		let placements: [Int32] = [
			ViewerAccessoryGeometry.placementTopLeft, ViewerAccessoryGeometry.placementTopRight,
			ViewerAccessoryGeometry.placementBottomLeft, ViewerAccessoryGeometry.placementBottomRight,
			ViewerAccessoryGeometry.placementTopCenter, ViewerAccessoryGeometry.placementBottomCenter,
		]
		for placement in placements {
			let rect = ViewerAccessoryGeometry.pageBarLayoutRect(
				contentFrame: contentFrame, margin: NSPoint(x: 5, y: 5),
				widthValue: 100, heightValue: 20, position: placement)
			XCTAssertTrue(rect.minX >= 0, "placement \(placement): minX \(rect.minX) should be >= 0")
			XCTAssertTrue(rect.maxX <= contentFrame.width, "placement \(placement): maxX \(rect.maxX) should be <= \(contentFrame.width)")
		}
	}

	func testPageBarLayoutRectLeftAndRightPlacementsDifferHorizontally() {
		let contentFrame = NSRect(x: 0, y: 0, width: 400, height: 300)
		let leftRect = ViewerAccessoryGeometry.pageBarLayoutRect(
			contentFrame: contentFrame, margin: .zero, widthValue: 100, heightValue: 20,
			position: ViewerAccessoryGeometry.placementTopLeft)
		let rightRect = ViewerAccessoryGeometry.pageBarLayoutRect(
			contentFrame: contentFrame, margin: .zero, widthValue: 100, heightValue: 20,
			position: ViewerAccessoryGeometry.placementTopRight)
		XCTAssertLessThan(leftRect.minX, rightRect.minX)
	}

	func testFilterStaysBesidePageNumberWhenLongNamesNeedTruncation() throws {
		let page = NSAttributedString(string: "#2/8 (" + String(repeating: "海", count: 80) + ".png)",
									  attributes: [.font: NSFont.systemFont(ofSize: 13)])
		let frame = NSRect(x: 0, y: 0, width: 260, height: 180)
		let label = try XCTUnwrap(ViewerAccessoryGeometry.filterLabel(page: page, query: "海 .png", frame: frame,
			margin: .zero, position: ViewerAccessoryGeometry.placementTopCenter, bar: .zero))
		XCTAssertEqual(label.condition?.string, "海 .png")
		XCTAssertTrue(label.page.string.hasPrefix("#2/8"))
		XCTAssertGreaterThanOrEqual(label.rect.minX, 9)
		XCTAssertLessThanOrEqual(label.rect.maxX, frame.maxX - 9)
	}

	func testPageStringLayoutRectTopCenterIsHorizontallyCentered() {
		let contentFrame = NSRect(x: 0, y: 0, width: 400, height: 300)
		let string = NSAttributedString(string: "1 / 10")
		let rect = ViewerAccessoryGeometry.pageStringLayoutRect(
			contentFrame: contentFrame, string: string, margin: .zero,
			position: ViewerAccessoryGeometry.placementTopCenter)
		XCTAssertEqual(rect.midX, contentFrame.midX, accuracy: 1.0)
	}

	func testPageBarAlignsWithPaintedPageNumberEdges() {
		let string = NSAttributedString(string: "#1/6 (67.jpg)", attributes: [.font: NSFont.systemFont(ofSize: 13)])
		let bar = NSRect(x: 0, y: 12, width: 201, height: 15)
		let point = NSPoint(x: 120, y: 40)
		for height in [15.0, 16.0] {
			var bar = bar
			bar.size.height = height
			for textBorder in [NSColor.clear, .black] {
				let outer = ViewerAccessoryGeometry.pageStringOuterRect(string, at: point, border: textBorder)
				XCTAssertEqual(outer.minX, point.x + 1 - (textBorder == .clear ? 0 : 0.75))
				for barBorder in [NSColor.clear, .white] {
					for position in Int32(0)...5 {
						let result = ViewerAccessoryGeometry.alignedPageBar(bar, with: outer, border: barBorder, position: position)
						let path = ViewerAccessoryGeometry.pageCapsule(result.insetBy(dx: 1, dy: 1))
						XCTAssertEqual(path.lineWidth, 1.5)
						let edge = barBorder == .clear ? 0 : path.lineWidth / 2
						let bounds = path.bounds.insetBy(dx: -edge, dy: -edge)
						XCTAssertEqual(result.size, bar.size)
						let gap = [0, 1, 4].contains(position) ? outer.minY - bounds.maxY : bounds.minY - outer.maxY
						XCTAssertEqual(gap, 4, accuracy: 0.001)
						switch position {
						case 0, 2: XCTAssertEqual(bounds.minX, outer.minX, accuracy: 0.001)
						case 1, 3: XCTAssertEqual(bounds.maxX, outer.maxX, accuracy: 0.001)
						default: XCTAssertEqual(bounds.midX, outer.midX, accuracy: 0.001)
						}
					}
				}
			}
		}
	}

	func testPageNumberCapsuleFitsLayoutAtDefaultAndCustomSizes() {
		XCTAssertEqual(ViewerAccessoryGeometry.defaultPageNumberFont.pointSize, 11)
		for font in [ViewerAccessoryGeometry.defaultPageNumberFont, NSFont.systemFont(ofSize: 21)] {
			let text = NSAttributedString(string: "#1/6 (67.jpg)", attributes: [.font: font])
			let rect = ViewerAccessoryGeometry.pageStringLayoutRect(contentFrame: NSRect(x: 0, y: 0, width: 600, height: 400),
																 string: text, margin: .zero, position: 1)
			let outer = ViewerAccessoryGeometry.pageStringOuterRect(text, at: rect.origin, border: .black)
			XCTAssertEqual(outer, rect.insetBy(dx: 0.25, dy: 0.25))
			XCTAssertGreaterThan(outer.height, text.size().height)
		}
	}

	func testIntRectRoundsToNearestInteger() {
		let rect = NSRect(x: 1.2, y: 2.6, width: 3.4, height: 4.5)
		let rounded = ViewerAccessoryGeometry.intRect(rect)
		XCTAssertEqual(rounded.origin.x, 1.0)
		XCTAssertEqual(rounded.origin.y, 3.0)
		XCTAssertEqual(rounded.size.width, 3.0)
		XCTAssertEqual(rounded.size.height, 5.0)
	}
}
