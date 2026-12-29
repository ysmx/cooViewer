import AppKit

final class InputButton: NSButton {
	var invoke: (() -> Void)?
	var entryID: UUID?
	var pairIndex: Int?
	private var tracking: NSTrackingArea?

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let tracking { removeTrackingArea(tracking) }
		guard pairIndex != nil else { return }
		let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited], owner: self)
		addTrackingArea(area)
		tracking = area
	}

	override func mouseEntered(with event: NSEvent) {
		super.mouseEntered(with: event)
		(superview as? InputShortcutList)?.highlight(pairIndex)
	}

	override func mouseExited(with event: NSEvent) {
		super.mouseExited(with: event)
		(superview as? InputShortcutList)?.highlight((window?.firstResponder as? InputButton)?.pairIndex)
	}

	override func becomeFirstResponder() -> Bool {
		guard super.becomeFirstResponder() else { return false }
		(superview as? InputShortcutList)?.highlight(pairIndex)
		return true
	}

	override func resignFirstResponder() -> Bool {
		guard super.resignFirstResponder() else { return false }
		(superview as? InputShortcutList)?.highlight(nil)
		return true
	}

	convenience init(_ title: String, id: String, invoke: @escaping () -> Void) {
		self.init(title: title, target: nil, action: #selector(press))
		self.invoke = invoke
		identifier = .init(id)
		target = self
		controlSize = .small
		font = .systemFont(ofSize: 12)
		bezelStyle = .roundRect
	}

	@objc private func press() { invoke?() }

	override func keyDown(with event: NSEvent) {
		if event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
		   let code = event.charactersIgnoringModifiers?.utf16.first {
			if code == 13 || code == 3 {
				if !event.isARepeat { performClick(nil) }
				return
			}
			if (0xF700...0xF703).contains(code), let list = superview as? InputShortcutList {
				list.moveFocus(from: self, code: code)
				return
			}
		}
		super.keyDown(with: event)
	}
}

// A column can hold any number of alternatives. Each button retains its own
// binding identity regardless of wrapping, filtering or display order.
final class InputShortcutList: NSView {
	private struct Row {
		let name: NSTextField
		let columns: [[NSView]]
		let add: InputButton?
		let code: Int32?
		var controls: [InputButton] { (columns.flatMap { $0 } + [add].compactMap { $0 }).compactMap { $0 as? InputButton } }
	}

	private final class Heading: NSView {
		let popup = NSPopUpButton()
		let columns: [NSTextField]
		let diagrams: [ShortcutCluster]
		var height: CGFloat { diagrams.isEmpty ? 27 : 65 }
		var originY: CGFloat = 0

		init(title: String, columnNames: [String], pairs: [ShortcutPair]) {
			columns = columnNames.map { NSTextField(labelWithString: $0) }
			diagrams = pairs.isEmpty ? [] : [false, true].map { ShortcutCluster(pairs: pairs, arrows: $0) }
			super.init(frame: .zero)
			for diagram in diagrams { addSubview(diagram) }
			popup.isBordered = false
			popup.font = .systemFont(ofSize: 12, weight: .semibold)
			popup.controlSize = .small
			popup.addItem(withTitle: title)
			popup.setAccessibilityLabel(inputString("Jump"))
			popup.toolTip = inputString("Jump")
			addSubview(popup)
			for label in columns {
				label.font = .systemFont(ofSize: 11)
				label.textColor = .secondaryLabelColor
				label.alignment = .center
				addSubview(label)
			}
		}

		required init?(coder: NSCoder) { fatalError() }

		override func draw(_ dirtyRect: NSRect) {
			NSColor.controlBackgroundColor.setFill()
			bounds.fill()
			NSColor.labelColor.withAlphaComponent(0.055).setFill()
			bounds.fill()
			NSColor.separatorColor.setFill()
			NSRect(x: 0, y: 0, width: bounds.width, height: 0.5).fill()
		}
	}

	struct Anchor {
		let code: Int32
		let offset: CGFloat
	}

	override var isFlipped: Bool { true }
	private var rows: [Row] = []
	private var bands: [(Int, String, Heading)] = []
	private var separators: [CGFloat] = []
	private var columnNames: [String] = []
	private var highlighted: Int?
	private var pairedButtons: [InputButton] = []

	func highlight(_ index: Int?) {
		guard highlighted != index else { return }
		highlighted = index
		bands.first?.2.diagrams.forEach { $0.highlighted = index }
		for button in pairedButtons {
			button.layer?.backgroundColor = button.pairIndex == index
				? NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor : nil
		}
	}

	func clear(columns: [String]) {
		subviews = []
		highlighted = nil
		pairedButtons.removeAll()
		rows.removeAll()
		bands.removeAll()
		columnNames = columns
		separators.removeAll()
	}

	func beginSection(_ title: String, pairs: [ShortcutPair] = []) {
		let heading = Heading(title: title, columnNames: columnNames, pairs: pairs)
		for diagram in heading.diagrams {
			diagram.hover = { [weak self] in self?.highlight($0) }
		}
		bands.append((rows.count, title, heading))
	}

	func append(_ name: String, columns: [[NSView]], add: InputButton? = nil, code: Int32? = nil) {
		let label = NSTextField(wrappingLabelWithString: name)
		label.font = .systemFont(ofSize: NSFont.systemFontSize)
		if let code { label.identifier = .init("label.\(code)") }
		if columns.allSatisfy(\.isEmpty) { label.textColor = .secondaryLabelColor }
		addSubview(label)
		for view in columns.joined() {
			addSubview(view)
			if let button = view as? InputButton, button.pairIndex != nil {
				button.wantsLayer = true
				button.layer?.cornerRadius = 5
				pairedButtons.append(button)
			}
		}
		if let add { addSubview(add) }
		rows.append(Row(name: label, columns: columns, add: add, code: code))
	}

	func finish() {
		if rows.isEmpty { append(inputString("NoMatch"), columns: []) }
		for (i, band) in bands.enumerated() {
			let popup = band.2.popup
			popup.identifier = .init("section.\(i)")
			popup.removeAllItems()
			popup.addItems(withTitles: bands.map { $0.1 })
			popup.selectItem(at: i)
			popup.target = self
			popup.action = #selector(jump(_:))
			addSubview(band.2)
		}
	}

	@objc private func jump(_ sender: NSPopUpButton) {
		let selected = sender.indexOfSelectedItem
		guard bands.indices.contains(selected), let index = bands.firstIndex(where: { $0.2.popup === sender }) else { return }
		sender.selectItem(at: index)
		scroll(NSPoint(x: 0, y: bands[selected].2.originY))
	}

	func pinHeadings() {
		let top = visibleRect.minY
		for (i, band) in bands.enumerated() {
			let bottom = i + 1 < bands.count ? bands[i + 1].2.originY : frame.height
			let y = max(band.2.originY, min(top, bottom - band.2.height))
			if band.2.frame.minY != y { band.2.setFrameOrigin(NSPoint(x: 0, y: y)) }
		}
	}

	func anchor() -> Anchor? {
		let top = visibleRect.minY
		let bandHeight = bands.last(where: { $0.2.originY <= top })?.2.height ?? 0
		guard top > 0, let row = rows.first(where: { $0.name.frame.midY > top + bandHeight }), let code = row.code else { return nil }
		return Anchor(code: code, offset: row.name.frame.midY - top)
	}

	func restore(_ anchor: Anchor?) {
		let y = anchor.flatMap { anchor in rows.first { $0.code == anchor.code }.map { $0.name.frame.midY - anchor.offset } }
		scroll(NSPoint(x: 0, y: y ?? 0))
		pinHeadings()
	}

	override func draw(_ dirtyRect: NSRect) {
		NSColor.separatorColor.withAlphaComponent(0.12).setFill()
		for y in separators where dirtyRect.minY <= y && dirtyRect.maxY >= y {
			NSRect(x: 0, y: y - 0.5, width: bounds.width, height: 0.5).fill()
		}
	}

	func reflow(size: NSSize) {
		let width = size.width
		guard width > 0 else { return }
		let keyboard = columnNames.count == 3
		let columnEnd = width - 36
		let start = min(width * (keyboard ? 0.43 : 0.4), 218)
		let available = max(1, columnEnd - start)
		let offsets: [CGFloat] = keyboard ? [0, 0.45, 0.70, 1] : [0, 1]
		func column(_ index: Int) -> NSRect {
			let left = round(start + offsets[index] * available)
			let right = round(start + offsets[index + 1] * available)
			return NSRect(x: left, y: 0, width: max(1, right - left), height: 0)
		}

		var y: CGFloat = 0
		var bandIndex = 0
		separators.removeAll(keepingCapacity: true)
		for (i, row) in rows.enumerated() {
			if bandIndex < bands.count && bands[bandIndex].0 == i {
				let heading = bands[bandIndex].2
				let bandHeight = heading.height
				heading.originY = y
				heading.frame = NSRect(x: 0, y: y, width: width, height: bandHeight)
				let popupWidth = min(start - 8, heading.popup.intrinsicContentSize.width + 6)
				heading.popup.frame = NSRect(x: 6, y: (bandHeight - 21) / 2, width: max(1, popupWidth), height: 21)
				for (col, diagram) in heading.diagrams.enumerated() {
					let region = column(col)
					let w = min(region.width - 2, 63)
					diagram.frame = NSRect(x: round(region.midX - w / 2), y: 23, width: w, height: 37)
				}
				for (col, label) in heading.columns.enumerated() {
					let region = column(col)
					label.frame = NSRect(x: region.minX, y: heading.diagrams.isEmpty ? 6 : 4, width: region.width, height: 15)
				}
				y += bandHeight
				bandIndex += 1
			}

			let labelWidth = max(1, row.columns.isEmpty ? width - 24 : start - 16)
			let measure = NSRect(x: 0, y: 0, width: labelWidth, height: 1000)
			let labelHeight = ceil(row.name.cell?.cellSize(forBounds: measure).height ?? 16)
			var height = max(32, labelHeight + 8)
			for (col, views) in row.columns.enumerated() where !views.isEmpty {
				let region = column(col)
				let limit = max(1, region.width - 4)
				var line: [NSView] = []
				var used: CGFloat = 0, dy: CGFloat = 0, lineHeight: CGFloat = 0
				func place() {
					var x = keyboard ? round(region.midX - used / 2) : region.minX
					for item in line {
						item.setFrameOrigin(NSPoint(x: x, y: dy + round((lineHeight - item.frame.height) / 2)))
						x += item.frame.width + 4
					}
					dy += lineHeight + 4
					used = 0
					lineHeight = 0
					line.removeAll(keepingCapacity: true)
				}
				for item in views {
					let intrinsic = item.intrinsicContentSize
					let w = min(limit, max(32, ceil(intrinsic.width) + 4))
					if !line.isEmpty && used + 4 + w > limit { place() }
					let h = item is NSButton ? max(22, ceil(intrinsic.height)) : ceil(intrinsic.height)
					item.setFrameSize(NSSize(width: w, height: h))
					used += (line.isEmpty ? 0 : 4) + w
					lineHeight = max(lineHeight, h)
					line.append(item)
				}
				place()
				let contentHeight = dy - 4
				height = max(height, contentHeight + 8)
				for view in views { view.frame.origin.y += y - floor(contentHeight / 2) }
			}
			for view in row.columns.joined() { view.frame.origin.y += floor(height / 2) }
			row.name.frame = NSRect(x: 10, y: y + floor((height - labelHeight) / 2), width: labelWidth, height: labelHeight)
			row.add?.frame = NSRect(x: width - 32, y: y + floor((height - 24) / 2), width: 24, height: 24)
			y += height
			separators.append(y)
		}
		// A second alternative (e.g. Z beside A) must not break the vertical
		// alignment of the four primary movement keys.
		if keyboard {
			let region = column(0)
			let primary = rows.compactMap { row -> InputButton? in
				guard let first = row.columns.first?.first as? InputButton, first.pairIndex != nil else { return nil }
				return first
			}
			if let center = primary.map({ $0.frame.midX }).min() {
				for button in primary {
					button.frame.origin.x = round(max(region.minX, center - button.frame.width / 2))
				}
			}
		}
		setFrameSize(NSSize(width: width, height: max(size.height, y)))
		pinHeadings()
		needsDisplay = true
	}

	func focus(entry: UUID?, fallback: NSUserInterfaceItemIdentifier? = nil) {
		let controls = rows.flatMap(\.controls)
		if let target = controls.first(where: { entry != nil && $0.entryID == entry })
			?? controls.first(where: { fallback != nil && $0.identifier == fallback }) {
			focus(target)
		}
	}

	func focusFirst() {
		if let first = rows.first(where: { !$0.controls.isEmpty })?.controls.first { focus(first) }
	}

	private func focus(_ button: InputButton) {
		let bandHeight = bands.last(where: { $0.2.originY <= button.frame.minY })?.2.height ?? 0
		scrollToVisible(button.frame.insetBy(dx: 0, dy: -4).union(button.frame.offsetBy(dx: 0, dy: -bandHeight - 4)))
		window?.makeFirstResponder(button)
	}

	func moveFocus(from current: InputButton, code: UInt16) {
		guard let i = rows.firstIndex(where: { $0.controls.contains(current) }) else { return }
		if code == 0xF702 || code == 0xF703 {
			let buttons = rows[i].controls
			guard let index = buttons.firstIndex(of: current) else { return }
			let next = index + (code == 0xF702 ? -1 : 1)
			if buttons.indices.contains(next) { focus(buttons[next]) }
			return
		}
		let step = code == 0xF700 ? -1 : 1
		var next = i + step
		while rows.indices.contains(next) {
			if let button = rows[next].controls.min(by: {
				abs($0.frame.midX - current.frame.midX) < abs($1.frame.midX - current.frame.midX)
			}) {
				focus(button)
				return
			}
			next += step
		}
	}
}
