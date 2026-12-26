import AppKit

@MainActor private func guideLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
	let label = NSTextField(labelWithString: text)
	label.font = .systemFont(ofSize: size, weight: weight)
	label.lineBreakMode = .byTruncatingTail
	return label
}

private final class GuideRowView: NSView {
	let row: ShortcutRow
	private let title: NSTextField
	private let keys: [NSTextField]
	var highlighted: Int? { didSet { if oldValue != highlighted { updateColors() } } }
	override var isFlipped: Bool { true }

	init(_ row: ShortcutRow) {
		self.row = row
		title = NSTextField(wrappingLabelWithString: row.title)
		title.font = .systemFont(ofSize: 12.5)
		keys = row.keys.map { guideLabel($0, size: 12, weight: .medium) }
		super.init(frame: .zero)
		wantsLayer = true
		layer?.cornerRadius = 6
		addSubview(title)
		for key in keys {
			key.alignment = .center
			key.wantsLayer = true
			key.layer?.cornerRadius = 4
			addSubview(key)
		}
		updateColors()
		setAccessibilityElement(true)
		setAccessibilityRole(.staticText)
		setAccessibilityLabel(([row.title] + row.keys).joined(separator: "  "))
		if let action = row.action { identifier = .init("guide.action.\(action)") }
	}

	required init?(coder: NSCoder) { fatalError() }

	private func updateColors() {
		let active = highlighted != nil
		layer?.backgroundColor = active ? NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor : nil
		title.textColor = active ? .white : NSColor(white: 0.92, alpha: 1)
		for (index, key) in keys.enumerated() {
			let lit = index == highlighted
			key.layer?.backgroundColor = lit ? NSColor.controlAccentColor.cgColor : NSColor(white: 1, alpha: 0.11).cgColor
			key.textColor = lit ? .white : NSColor(white: 0.95, alpha: 1)
		}
	}

	func place(width: CGFloat) -> CGFloat {
		let maxWidth = max(50, width * 0.55)
		var maxUsed: CGFloat = 0
		var keyHeight: CGFloat = 19
		if !row.positionRows.isEmpty {
			let count = row.positionRows.map(\.count).max() ?? 1
			let w = min(26, floor((maxWidth + 3) / CGFloat(count)) - 3)
			maxUsed = CGFloat(count) * (w + 3) - 3
			keyHeight = CGFloat(row.positionRows.count) * 22 - 3
			var index = 0
			for (r, line) in row.positionRows.enumerated() {
				for (c, key) in line.enumerated() where key != nil {
					keys[index].frame = NSRect(x: width - 6 - maxUsed + CGFloat(c) * (w + 3),
											   y: CGFloat(r * 22), width: w, height: 19)
					index += 1
				}
			}
		} else {
			var used: CGFloat = 0, line: [NSTextField] = []
			func finishLine() {
				var x = width - 6 - used
				for key in line {
					key.setFrameOrigin(NSPoint(x: x, y: keyHeight - 19))
					x += key.frame.width + 4
				}
				maxUsed = max(maxUsed, used)
				used = 0
				line.removeAll(keepingCapacity: true)
			}
			for key in keys {
				let w = min(maxWidth, max(23, ceil(key.intrinsicContentSize.width) + 9))
				if used > 0 && used + w + 4 > maxWidth { finishLine(); keyHeight += 23 }
				key.setFrameSize(NSSize(width: w, height: 19))
				used += (line.isEmpty ? 0 : 4) + w
				line.append(key)
			}
			finishLine()
		}
		let labelWidth = max(1, width - maxUsed - 22)
		let h = ceil(title.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: labelWidth, height: 1000)).height ?? 17)
		let height = max(keyHeight, h) + 8
		title.frame = NSRect(x: 6, y: floor((height - h) / 2), width: labelWidth, height: h)
		for key in keys { key.frame.origin.y += floor((height - keyHeight) / 2) }
		return height
	}
}

private final class GuideList: NSView {
	override var isFlipped: Bool { true }
	var rows: [GuideRowView] = []
	var diagrams: [ShortcutCluster] = []
	private var pairs: [ShortcutPair] = []
	private var legends: [String] = []
	private var directions: [NSTextField] = []

	// Return the title of the very same item that was highlighted.
	@discardableResult func highlight(_ target: ShortcutMap.Target?) -> String? {
		let pair: Int?
		if case .pair(let match) = target { pair = pairs.firstIndex(of: match) }
		else { pair = nil }
		for diagram in diagrams { diagram.highlighted = pair.map { pairs[$0].index } }
		for (i, direction) in directions.enumerated() {
			direction.textColor = i == pair ? .controlAccentColor : .labelColor
		}
		var title = pair.map { legends[$0] }
		for view in rows {
			if case .command(let command, let cap) = target, view.row.command == command,
			   let index = view.row.caps.firstIndex(of: cap) {
				view.highlighted = index
				title = view.row.title
			} else { view.highlighted = nil }
		}
		return title
	}

	private func reset() {
		subviews = []
		rows.removeAll()
		diagrams.removeAll()
		directions.removeAll()
		pairs = []
		legends = []
	}

	private func rule(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
		let bar = NSView(frame: NSRect(x: x, y: y, width: width, height: height))
		bar.wantsLayer = true
		bar.layer?.backgroundColor = NSColor(white: 1, alpha: 0.14).cgColor
		addSubview(bar)
	}

	private func layoutDiagrams(_ map: ShortcutMap, width: CGFloat) -> CGFloat {
		pairs = map.pairs
		legends = map.legends
		guard !pairs.isEmpty else { return 0 }
		let wide = width >= 516
		let start = wide ? 7 : floor((width - 188) / 2)
		for i in 0...1 {
			let diagram = ShortcutCluster(pairs: pairs, arrows: i == 1)
			diagram.frame = NSRect(x: start + CGFloat(i * 106), y: 7, width: 82, height: 51)
			diagram.hover = { [weak self] index in
				guard let self else { return }
				let pair = self.pairs.first { $0.index == index }
				self.highlight(pair.map(ShortcutMap.Target.pair))
			}
			addSubview(diagram)
			diagrams.append(diagram)
		}
		let left: CGFloat = wide ? 215 : 6
		let w = (width - left) / 2
		var rowHeight: CGFloat = 24
		for (i, pair) in pairs.enumerated() {
			let label = NSTextField(wrappingLabelWithString: pair.arrow.label + "  " + map.legends[i])
			label.font = .systemFont(ofSize: 12, weight: .medium)
			let h = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w - 4, height: 100)).height ?? 16
			rowHeight = max(rowHeight, ceil(h) + 4)
			directions.append(label)
			addSubview(label)
		}
		for (i, label) in directions.enumerated() {
			let position = [2, 0, 3, 1][pairs[i].index]
			label.frame = NSRect(x: left + CGFloat(position % 2) * w, y: (wide ? 13 : 67) + CGFloat(position / 2) * rowHeight,
								 width: w - 4, height: rowHeight)
		}
		let bottom = (wide ? 20 : 71) + rowHeight * 2
		rule(x: 5, y: bottom, width: width - 10, height: 1)
		return bottom + 4
	}

	func show(_ map: ShortcutMap, width: CGFloat) {
		reset()
		let top = layoutDiagrams(map, width: width)
		let wide = width >= 538
		let w = wide ? floor((width - 22) / 2) : width
		var y = [top, top]
		for (i, section) in map.sections.enumerated() {
			let col = wide && (i == 1 || (i > 1 && y[1] < y[0])) ? 1 : 0
			let x = col == 0 ? 0 : w + 22
			let label = guideLabel(inputString(section.name), size: 11.5, weight: .semibold)
			label.textColor = NSColor(white: 0.68, alpha: 1)
			label.frame = NSRect(x: x + 6, y: y[col] + 10, width: w - 10, height: 17)
			addSubview(label)
			y[col] += 30
			for row in section.rows {
				let view = GuideRowView(row)
				let height = view.place(width: w)
				view.frame = NSRect(x: x, y: y[col], width: w, height: height)
				addSubview(view)
				rows.append(view)
				y[col] += height
			}
		}
		let height = max(y[0], y[1]) + 10
		if wide && y[1] > top { rule(x: w + 11, y: top + 12, width: 1, height: height - top - 24) }
		setFrameSize(NSSize(width: width, height: height))
	}

	func changes(_ comparison: ShortcutChanges, width: CGFloat) {
		reset()
		comparison.populate(self, width: width, compact: false)
	}
}

extension ShortcutChanges {
	@MainActor func populate(_ view: NSView, width: CGFloat, compact: Bool) {
		let wide = width > 373
		let oldWidth: CGFloat = wide ? 96 : 68
		let newWidth: CGFloat = wide ? 106 : 86
		let first = width - oldWidth - newWidth - 25
		var y: CGFloat = 4
		let header = (inputString("ChangeHeading"), previousTitle, inputString(compact ? "AfterUpdate" : "NewLayout"))
		for (i, row) in ([header] + rows).enumerated() {
			let title = NSTextField(wrappingLabelWithString: row.0)
			title.font = .systemFont(ofSize: i == 0 ? 11 : 13, weight: i == 0 ? .semibold : .regular)
			let previous = NSTextField(wrappingLabelWithString: row.1)
			previous.font = .systemFont(ofSize: i == 0 ? 11 : 13)
			let arrow = guideLabel(i == 0 ? "" : "→", size: 13)
			let current = NSTextField(wrappingLabelWithString: row.2)
			current.font = .systemFont(ofSize: i == 0 ? 11 : 13, weight: .semibold)
			previous.textColor = .secondaryLabelColor
			arrow.textColor = .secondaryLabelColor
			if i == 0 { title.textColor = .secondaryLabelColor; current.textColor = .secondaryLabelColor }
			let fields = [(title, first - 5), (previous, oldWidth), (arrow, CGFloat(25)), (current, newWidth)]
			var x: CGFloat = 5, h: CGFloat = compact ? 27 : (i == 0 ? 30 : 38)
			for (field, w) in fields {
				if field !== title { field.alignment = .center }
				if field.stringValue == "—" { field.setAccessibilityLabel(inputString("Unassigned")) }
				let bounds = NSRect(x: 0, y: 0, width: w, height: 1000)
				let height = ceil(field.cell?.cellSize(forBounds: bounds).height ?? 17)
				field.frame = NSRect(x: x, y: 0, width: w, height: height)
				h = max(h, height + (compact ? 6 : 10))
				x += w
			}
			for (field, _) in fields {
				field.frame.origin.y = y + floor((h - field.frame.height) / 2)
				view.addSubview(field)
			}
			y += h
			if i < rows.count && (!compact || i == 0) {
				let rule = NSBox(frame: NSRect(x: 5, y: y, width: width - 10, height: 1))
				rule.boxType = .separator
				view.addSubview(rule)
			}
		}
		view.setFrameSize(NSSize(width: width, height: y + 6))
	}
}

// With no reader the guide describes the saved bindings, including commands
// that need a book. Changing this window's mode never changes the reader.
@objc final class ShortcutReferenceWindow: NSWindow {
	private let guide: ShortcutGuide
	private let context = ShortcutContext()
	fileprivate let modes = NSSegmentedControl(labels: InputCatalog.modeLabels, trackingMode: .selectOne,
											 target: nil, action: nil)

	@objc init(guide: ShortcutGuide) {
		self.guide = guide
		let available = NSScreen.main?.visibleFrame.size ?? NSSize(width: 660, height: 760)
		let size = NSSize(width: min(660, available.width), height: min(690, max(240, available.height - 64)))
		super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
				   backing: .buffered, defer: false)
		title = inputString("Guide")
		appearance = guide.appearance
		isReleasedWhenClosed = false
		isRestorable = false
		modes.identifier = .init("guide.modes")
		modes.setAccessibilityLabel(inputString("DisplayMode"))
		modes.controlSize = .small
		modes.selectedSegment = 0
		modes.target = self
		modes.action = #selector(selectMode)
		contentMinSize = NSSize(width: max(400, modes.intrinsicContentSize.width + 40), height: 240)
		context.preview = true
		center()
	}

	@objc func update(readFromLeft: Bool) {
		context.readFromLeft = readFromLeft
		selectMode()
	}

	@objc private func selectMode() {
		guard let contentView else { return }
		context.mode = Int32(modes.selectedSegment)
		guide.present(in: contentView, context: context, changes: guide.showingChanges)
	}

	override func cancelOperation(_ sender: Any?) { performClose(sender) }

	override func keyDown(with event: NSEvent) {
		if event.charactersIgnoringModifiers == "\u{1b}" || (ShortcutGuide.isQuestionMark(event) && guide.canToggleWithQuestionMark) {
			if !event.isARepeat { performClose(nil) }
			return
		}
		super.keyDown(with: event)
	}

	override func close() {
		if guide.window === self { guide.detach() }
		super.close()
	}
}

// In a reader the guide never becomes key or first responder, including
// when attached to the original-size panel, which closes on blur.
@objc final class ShortcutGuide: NSView {
	private let title = guideLabel("", size: 14, weight: .semibold)
	private let feedback = guideLabel("", size: 12, weight: .medium)
	private let close = NSButton(title: "×", target: nil, action: nil)
	private let change = NSButton(title: "", target: nil, action: nil)
	private let hint = guideLabel("", size: 11.5)
	private let scroll = NSScrollView()
	private let list = GuideList()
	private var catalog: InputCatalog!
	private let notice: ShortcutChangeNotice?
	private var comparison: ShortcutChanges?
	private var arrays: BindingArrays = [:]
	private var physical: [UInt16] = []
	private var map: ShortcutMap?
	private var pendingReset: DispatchWorkItem?
	private var dragStart: NSPoint?
	private var fraction: NSPoint?
	private var lastWidth: CGFloat = 0
	private var activeTarget: ShortcutMap.Target?
	@objc private(set) var showingChanges = false
	@objc var visible: Bool { superview != nil }
	@objc var canToggleWithQuestionMark: Bool { map?.hasQuestionShortcut == true }
	override var isFlipped: Bool { true }

	override convenience init(frame: NSRect) {
		self.init(frame: frame, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
	}

	init(frame: NSRect, version: String?) {
		notice = ShortcutChangeNotice(version: version)
		super.init(frame: frame)
		identifier = .init("shortcutGuide")
		// AppKit skips resize(withOldSuperviewSize:) for a fixed-size subview.
		autoresizingMask = [.width, .height]
		appearance = NSAppearance(named: .darkAqua)
		wantsLayer = true
		layer?.borderColor = NSColor(white: 1, alpha: 0.2).cgColor
		layer?.backgroundColor = NSColor(white: 0.115, alpha: 0.98).cgColor
		shadow = NSShadow()
		layer?.shadowColor = NSColor.black.cgColor
		layer?.shadowOpacity = 0.35
		layer?.shadowRadius = 16
		layer?.shadowOffset = CGSize(width: 0, height: -4)
		close.identifier = .init("guide.close")
		close.setAccessibilityLabel(NSLocalizedString("Close", comment: ""))
		close.font = .systemFont(ofSize: 19)
		close.action = #selector(dismiss)
		change.identifier = .init("guide.changes")
		change.font = .systemFont(ofSize: 12, weight: .medium)
		change.alignment = .left
		change.action = #selector(switchPage)
		for button in [close, change] {
			button.target = self
			button.isBordered = false
			button.refusesFirstResponder = true
			button.focusRingType = .none
		}
		feedback.alignment = .right
		feedback.identifier = .init("guide.feedback")
		feedback.textColor = .white
		hint.alignment = .right
		hint.textColor = .secondaryLabelColor
		scroll.drawsBackground = false
		scroll.borderType = .noBorder
		scroll.hasVerticalScroller = true
		scroll.scrollerStyle = .overlay
		scroll.documentView = list
		scroll.contentView.postsBoundsChangedNotifications = true
		NotificationCenter.default.addObserver(self, selector: #selector(updateScrollEdges),
			name: NSView.boundsDidChangeNotification, object: scroll.contentView)
		for v in [scroll, title, feedback, close, hint] as [NSView] { addSubview(v) }
		if notice != nil { addSubview(change) }
	}

	required init?(coder: NSCoder) { fatalError() }

	fileprivate static func isQuestionMark(_ event: NSEvent) -> Bool {
		event.charactersIgnoringModifiers == "?" && event.modifierFlags.intersection([.command, .control, .option]).isEmpty
	}

	@objc static func canUseQuestionMark(_ context: ShortcutContext?, arrays: BindingArrays, event: NSEvent?) -> Bool {
		if let event, !isQuestionMark(event) { return false }
		let context = context ?? ShortcutContext()
		return ShortcutMap.canUseQuestionMark(ShortcutMap.bindings(arrays, context: context), context: context, event: event)
	}

	@objc func configure(_ menu: NSMenu, arrays: BindingArrays, previous: BindingArrays?, standard: BindingArrays) {
		catalog = InputCatalog(menu: menu, domain: .key)
		comparison = notice?.comparison(previous: previous, standard: standard, catalog: catalog)
		self.arrays = arrays
		physical = ShortcutPair.physicalKeys()
		if showingChanges { relayout(reset: false, rebuild: true) }
	}

	@objc func present(in host: NSView, context: ShortcutContext, changes requestedChanges: Bool) {
		let changes = requestedChanges && comparison != nil
		let newHost = host !== superview
		if newHost, let reference = window as? ShortcutReferenceWindow { reference.close() }
		let newMap = ShortcutMap(arrays: arrays, context: context, catalog: catalog, physical: physical)
		if !newHost && newMap == map && changes == showingChanges { return }
		let reset = newHost || changes != showingChanges || map?.shelf != newMap.shelf
			|| map?.mode != newMap.mode || map?.original != newMap.original || map?.grid != newMap.grid
		map = newMap
		showingChanges = changes
		if newHost {
			removeFromSuperview()
			host.addSubview(self, positioned: .above, relativeTo: nil)
			let reference = host.window as? ShortcutReferenceWindow
			if let reference { addSubview(reference.modes) }
			close.isHidden = reference != nil
			layer?.cornerRadius = reference == nil ? 14 : 0
			layer?.borderWidth = reference == nil ? 1 : 0
		}
		relayout(reset: reset, rebuild: true)
	}

	@objc func dismiss() {
		if let reference = window as? ShortcutReferenceWindow { reference.close() }
		else { detach() }
	}

	fileprivate func detach() {
		clearHighlight()
		(window as? ShortcutReferenceWindow)?.modes.removeFromSuperview()
		map = nil
		removeFromSuperview()
		showingChanges = false
	}

	@objc private func switchPage() {
		guard comparison != nil else { return }
		showingChanges.toggle()
		relayout(reset: true, rebuild: true)
	}

	override func resize(withOldSuperviewSize oldSize: NSSize) {
		relayout(reset: false, rebuild: false)
	}

	private func relayout(reset: Bool, rebuild: Bool) {
		guard let host = superview, let map else { return }
		let size = host.bounds.size
		let reference = host.window as? ShortcutReferenceWindow
		let inset: CGFloat = size.width > 580 ? 24 : 8
		let width = reference == nil ? min(showingChanges ? 502 : 638, max(1, size.width - inset * 2)) : size.width
		let viewport = max(1, width - 28)
		let contentWidth = max(showingChanges ? 270 : 210, viewport)
		let header: CGFloat = 44
		let footer: CGFloat = notice == nil ? 26 : 42
		let savedY = scroll.contentView.bounds.minY
		if rebuild || contentWidth != lastWidth {
			if showingChanges, let comparison { list.changes(comparison, width: contentWidth) }
			else { list.show(map, width: contentWidth) }
			if let activeTarget, list.highlight(activeTarget) == nil { clearHighlight() }
			lastWidth = contentWidth
		}
		let height: CGFloat
		if let reference {
			height = size.height
			frame = host.bounds
			reference.modes.isHidden = showingChanges
			reference.modes.frame = NSRect(x: 18, y: 10, width: width - 36, height: 24)
		} else {
			let maxHeight = size.height - (size.height > 500 ? 114 : 16)
			let fullHeight = list.frame.height + header + footer
			height = min(max(96, maxHeight), showingChanges ? fullHeight : min(fullHeight, 524))
			var origin = NSPoint(x: size.width - width - inset, y: (size.height - height) / 2)
			if let fraction {
				origin = NSPoint(x: fraction.x * (size.width - width), y: fraction.y * (size.height - height))
			}
			frame = NSRect(origin: origin, size: NSSize(width: width, height: height)).integral
		}
		title.isHidden = reference != nil && !showingChanges
		title.stringValue = (showingChanges ? notice?.title : nil) ?? inputString("Guide")
		title.frame = NSRect(x: 20, y: 14, width: max(0, min(width - 58, title.intrinsicContentSize.width + 4)), height: 20)
		feedback.frame = NSRect(x: title.frame.maxX + 4, y: 15, width: max(0, width - title.frame.maxX - 51), height: 19)
		feedback.isHidden = showingChanges || reference != nil
		close.frame = NSRect(x: width - 40, y: 9, width: 29, height: 27)
		scroll.hasHorizontalScroller = contentWidth > viewport
		scroll.frame = NSRect(x: 14, y: header, width: viewport, height: max(1, height - header - footer))
		var hintStart: CGFloat = 18
		if let notice {
			let label = showingChanges ? inputString("ToCurrent") : notice.title
			change.title = label + "  ›"
			change.setAccessibilityLabel(label)
			change.frame = NSRect(x: 18, y: height - 35, width: max(0, min(width - 34, change.intrinsicContentSize.width + 8)), height: 26)
			hintStart = change.frame.maxX + 4
		}
		hint.stringValue = map.hasQuestionShortcut ? "?   " + inputString("ToggleHint") : "Esc   " + NSLocalizedString("Close", comment: "")
		hint.frame = NSRect(x: hintStart, y: height - footer / 2 - 9, width: max(0, width - hintStart - 21), height: 18)
		hint.isHidden = hint.intrinsicContentSize.width > hint.frame.width
		list.scroll(NSPoint(x: 0, y: reset ? 0 : min(savedY, max(0, list.frame.height - scroll.contentSize.height))))
		updateScrollEdges()
		needsDisplay = true
	}

	@objc private func updateScrollEdges() {
		let clip = scroll.contentView
		let visible = clip.documentVisibleRect
		guard visible.height > 0 else { return }
		let top = visible.minY > 0.5
		let bottom = list.bounds.height - visible.maxY > 0.5
		guard top || bottom else { clip.layer?.mask = nil; return }
		let mask = clip.layer?.mask as? CAGradientLayer ?? CAGradientLayer()
		let opaque = NSColor.black.cgColor, clear = NSColor.clear.cgColor
		let edge = min(0.25, 13 / visible.height)
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		mask.frame = clip.bounds
		mask.startPoint = .zero
		mask.endPoint = CGPoint(x: 0, y: 1)
		mask.colors = [top ? clear : opaque, opaque, opaque, bottom ? clear : opaque]
		mask.locations = [0, NSNumber(value: Double(edge)), NSNumber(value: Double(1 - edge)), 1]
		if clip.layer?.mask !== mask { clip.layer?.mask = mask }
		CATransaction.commit()
	}

	override func hitTest(_ point: NSPoint) -> NSView? {
		let hit = super.hitTest(point)
		return hit === title || hit === feedback ? self : hit
	}

	override func draw(_ dirtyRect: NSRect) {
		NSColor(white: 1, alpha: 0.14).setFill()
		let width = max(0, bounds.width - 36)
		NSRect(x: 18, y: scroll.frame.minY - 1, width: width, height: 1).fill()
		if notice != nil {
			NSRect(x: 18, y: scroll.frame.maxY, width: width, height: 1).fill()
		}
	}

	override func mouseDown(with event: NSEvent) {
		guard !(window is ShortcutReferenceWindow) else { return }
		dragStart = NSPoint(x: event.locationInWindow.x - frame.minX, y: event.locationInWindow.y - frame.minY)
	}

	override func mouseDragged(with event: NSEvent) {
		guard let start = dragStart, let host = superview else { return }
		let dx = max(1, host.bounds.width - frame.width), dy = max(1, host.bounds.height - frame.height)
		let x = min(dx, max(0, event.locationInWindow.x - start.x)), y = min(dy, max(0, event.locationInWindow.y - start.y))
		fraction = NSPoint(x: x / dx, y: y / dy)
		setFrameOrigin(NSPoint(x: round(x), y: round(y)))
	}

	override func mouseUp(with event: NSEvent) { dragStart = nil }

	@objc func highlight(_ event: NSEvent) {
		guard visible, !showingChanges else { return }
		guard let hit = map?.target(for: event), let action = list.highlight(hit.target) else {
			clearHighlight()
			return
		}
		activeTarget = hit.target
		feedback.stringValue = hit.key.label + "   " + action
		pendingReset?.cancel()
		let reset = DispatchWorkItem { [weak self] in self?.clearHighlight() }
		pendingReset = reset
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: reset)
	}

	private func clearHighlight() {
		pendingReset?.cancel()
		pendingReset = nil
		activeTarget = nil
		feedback.stringValue = ""
		list.highlight(nil)
	}
}
