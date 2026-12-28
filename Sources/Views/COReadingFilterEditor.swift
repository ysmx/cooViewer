import AppKit

private func localized(_ english: String, _ japanese: String) -> String {
    Bundle.main.preferredLocalizations.first == "ja" ? japanese : english
}

@MainActor
@objc(COReadingFilterEditor)
final class COReadingFilterEditor: NSObject, NSTextFieldDelegate {
    private static let topInset: CGFloat = 16
    private static let height: CGFloat = 40
    @objc static var headerHeight: CGFloat { topInset + height + 12 }

    private let icon = NSImageView(image: COReadingFilterEditor.filterImage())
    private let spinner = NSProgressIndicator()
    private var closeWhenReady = false
    private let bar = NSView()
    private let input = NSTextField()
    private let count = NSTextField(labelWithString: "")
    private let clear = NSButton()
    private let confirm = NSButton()
    private weak var previousResponder: NSResponder?
    private var lastQuery = ""
    private var changed: ((String) -> Void)?
    private var finished: ((Bool) -> Void)?
    private var monitor: Any?
    private weak var fieldEditor: NSTextView?
    private var originalSelection: [NSAttributedString.Key: Any]?
    private var originalCaret: NSColor?

    @objc var isVisible: Bool { bar.superview != nil }

    @objc(emptyImageForName:query:)
    static func emptyImage(for name: String, query: String) -> NSImage {
        let message = localized("No matching items here", "この場所に一致する項目がありません")
        return NSImage(size: NSSize(width: 600, height: 240), flipped: false) { rect in
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingMiddle
            NSColor.black.setFill()
            rect.fill()
            for (text, y, size) in [(name, 140.0, 18.0), (message, 111.0, 15.0), (query, 82.0, 14.0)] {
                (text as NSString).draw(in: NSRect(x: 24, y: y, width: 552, height: 26),
                    withAttributes: [.font: NSFont.systemFont(ofSize: size),
                                     .foregroundColor: NSColor.white, .paragraphStyle: style])
            }
            return true
        }
    }

    @objc(showSiblingNoticeForName:inWindow:)
    static func showSiblingNotice(for name: String, in window: NSWindow?) {
        guard let window else { return }
        let message = localized("No other places at this level", "同じ階層にほかの場所がありません")
        showNotice(name + "　" + message, in: window)
    }

    private static let notices = NSHashTable<NSTextField>.weakObjects()

    @objc(clearNoticeInWindow:)
    static func clearNotice(in window: NSWindow?) {
        guard let window else { return }
        for label in notices.allObjects where label.window === window {
            label.removeFromSuperview()
        }
    }

    @objc(showNotice:inWindow:)
    static func showNotice(_ message: String, in window: NSWindow) {
        guard let host = window.contentView else { return }
        clearNotice(in: window)
        let label = NSTextField(labelWithString: message)
        notices.add(label)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.drawsBackground = true
        label.backgroundColor = NSColor(white: 0.12, alpha: 0.96)
        label.sizeToFit()
        let width = min(host.bounds.width, label.frame.width + 32)
        let inset = min(52, max(0, (host.bounds.height - 28) / 2))
        let y = host.isFlipped ? host.bounds.maxY - inset - 28 : host.bounds.minY + inset
        label.frame = NSRect(x: host.bounds.midX - width / 2, y: y, width: width, height: 28)
        host.addSubview(label)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { label.removeFromSuperview() }
    }

    @objc static func filterImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { _ in
            ViewerAccessoryGeometry.drawFilterMark(in: NSRect(x: 1, y: 1, width: 20, height: 20), color: .white)
            return true
        }
        image.isTemplate = true
        return image
    }

    override init() {
        super.init()
        bar.translatesAutoresizingMaskIntoConstraints = false
        let width = bar.widthAnchor.constraint(equalToConstant: 490)
        width.priority = .defaultHigh
        width.isActive = true
        bar.heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        bar.appearance = NSAppearance(named: .darkAqua)
        bar.wantsLayer = true
        if let layer = bar.layer {
            layer.backgroundColor = NSColor(white: 0.17, alpha: 1).cgColor
            layer.cornerRadius = 13
            if #available(macOS 10.15, *) { layer.cornerCurve = .continuous }
            layer.borderColor = NSColor(white: 1, alpha: 0.19).cgColor
            layer.borderWidth = 0.75
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.32
            layer.shadowRadius = 8
            layer.shadowOffset = CGSize(width: 0, height: -3)
        }

        input.delegate = self
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.usesSingleLineMode = true
        input.font = .systemFont(ofSize: 15)
        input.textColor = .white
        input.placeholderAttributedString = NSAttributedString(
            string: localized("Example  .jpg -draft", "例　.jpg -下書き"),
            attributes: [.foregroundColor: NSColor(white: 0.66, alpha: 1)])
        input.setAccessibilityLabel(localized("Filter by filename", "ファイル名で絞り込む"))
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        count.textColor = NSColor(white: 0.73, alpha: 1)
        count.lineBreakMode = .byTruncatingMiddle
        count.usesSingleLineMode = true
        count.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        input.setContentHuggingPriority(.init(1), for: .horizontal)
        input.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(spinner)
        icon.contentTintColor = NSColor(white: 0.82, alpha: 1)
        let controls = [icon, input, count, clear, confirm] as [NSView]
        for view in controls {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
            view.centerYAnchor.constraint(equalTo: bar.centerYAnchor).isActive = true
        }
        for (left, right) in zip(controls, controls.dropFirst()) {
            right.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: 7).isActive = true
        }
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: icon.centerYAnchor)
        ])
        icon.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12).isActive = true
        confirm.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8).isActive = true
        let inputWidth = input.widthAnchor.constraint(greaterThanOrEqualTo: bar.widthAnchor, multiplier: 0.33)
        inputWidth.priority = .defaultHigh
        inputWidth.isActive = true
        for button in [clear, confirm] {
            button.isBordered = false
            button.image = Self.actionImage(confirm: button === confirm)
            button.imagePosition = .imageOnly
            button.focusRingType = .none
            button.target = self
            button.action = button === clear ? #selector(clearInput) : #selector(commit)
            button.toolTip = button === clear ? localized("Clear text", "入力を消す") : localized("Done", "入力を終了")
            button.setAccessibilityLabel(button.toolTip)
            button.widthAnchor.constraint(equalToConstant: 24).isActive = true
            button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        }
    }

    private static func actionImage(confirm: Bool) -> NSImage {
        NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            let path = NSBezierPath()
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            if confirm {
                NSColor(white: 0.94, alpha: 1).setFill()
                NSBezierPath(ovalIn: rect).fill()
                NSColor(white: 0.12, alpha: 1).setStroke()
                path.move(to: NSPoint(x: 7, y: 12))
                path.line(to: NSPoint(x: 10.5, y: 8.5))
                path.line(to: NSPoint(x: 17, y: 15.5))
            } else {
                NSColor(white: 0.72, alpha: 1).setStroke()
                path.move(to: NSPoint(x: 8, y: 8))
                path.line(to: NSPoint(x: 16, y: 16))
                path.move(to: NSPoint(x: 8, y: 16))
                path.line(to: NSPoint(x: 16, y: 8))
            }
            path.stroke()
            return true
        }
    }

    @objc(presentInWindow:query:changed:finished:)
    func present(in window: NSWindow, query: String, changed: @escaping (String) -> Void,
                 finished: @escaping (Bool) -> Void) {
        dismiss()
        guard let host = window.contentView else { return }
        previousResponder = window.firstResponder
        self.changed = changed
        self.finished = finished
        lastQuery = query
        input.stringValue = query
        clear.isHidden = query.isEmpty
        count.stringValue = ""
        count.toolTip = nil
        confirm.isEnabled = false
        host.addSubview(bar)
        var top = host.topAnchor
        if #available(macOS 11, *) { top = host.safeAreaLayoutGuide.topAnchor }
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -32),
            bar.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            bar.topAnchor.constraint(equalTo: top, constant: Self.topInset)
        ])
        selectAll()
        // Viewer menu equivalents can otherwise consume text editing shortcuts first.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .swipe]) { [weak self] event in
            guard let self = self, let host = self.bar.window, host.isKeyWindow,
                  event.window === host else { return event }
            if event.type != .keyDown {
                if event.type == .scrollWheel || event.type == .swipe { return nil }
                if self.bar.bounds.contains(self.bar.convert(event.locationInWindow, from: nil)) { return event }
                self.commit()
                return self.isVisible ? nil : event
            }
            if self.input.currentEditor() == nil { host.makeFirstResponder(self.input) }
            guard let editor = self.input.currentEditor() as? NSTextView else { return event }
            // Unmodified viewer equivalents (including Return) must reach the input
            // method before AppKit looks up a matching menu item.
            if !event.modifierFlags.contains(.command) {
                editor.keyDown(with: event)
                return nil
            }
            guard !editor.hasMarkedText() else { return event }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if flags == .command {
                switch event.charactersIgnoringModifiers {
                case "f": self.selectAll()
                case "a": editor.selectAll(nil)
                case "c": editor.copy(nil)
                case "x": editor.cut(nil)
                case "v": editor.paste(nil)
                case "z": editor.undoManager?.undo()
                default: return event
                }
            } else if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
                editor.undoManager?.redo()
            } else { return event }
            return nil
        }
    }

    @objc func beginChecking() {
        closeWhenReady = false
        icon.isHidden = true
        spinner.startAnimation(nil)
        count.stringValue = localized("Checking…", "確認中…")
        count.toolTip = nil
    }

    @objc func updateCheckedCount(_ total: UInt) {
        count.stringValue = localized("\(total) checked", "\(total)件確認済み")
    }

    @objc func finishChecking() {
        spinner.stopAnimation(nil)
        icon.isHidden = false
        if closeWhenReady {
            closeWhenReady = false
            finished?(true)
        }
    }

    @objc(updateStatus:)
    func updateStatus(_ status: String) {
        count.stringValue = status
        count.toolTip = status
        confirm.isEnabled = true
    }

    @objc(updateMatches:total:places:)
    func updateMatches(_ matches: Int, total: Int, places: Int) {
        updateStatus(places > 0
            ? localized("\(matches) matches · \(places) other places", "\(matches)件一致・ほかに経路\(places)件")
            : localized("\(matches) of \(total)", "\(total)件中\(matches)件"))
    }

    @objc func selectAll() {
        bar.window?.makeFirstResponder(input)
        input.selectText(nil)
        guard let editor = input.currentEditor() as? NSTextView, editor !== fieldEditor else { return }
        // AppKit reuses the field editor across controls in the same window.
        fieldEditor = editor
        originalSelection = editor.selectedTextAttributes
        originalCaret = editor.insertionPointColor
        editor.insertionPointColor = .white
        editor.selectedTextAttributes = [.backgroundColor: NSColor(white: 0.41, alpha: 1), .foregroundColor: NSColor.white]
    }

    private func restoreFieldEditor() {
        if let originalSelection = originalSelection { fieldEditor?.selectedTextAttributes = originalSelection }
        if let originalCaret = originalCaret { fieldEditor?.insertionPointColor = originalCaret }
        fieldEditor = nil
        originalSelection = nil
        originalCaret = nil
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        restoreFieldEditor()
    }

    @objc func dismiss() {
        closeWhenReady = false
        finishChecking()
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        changed = nil
        finished = nil
        restoreFieldEditor()
        input.abortEditing()
        if let window = bar.window { window.makeFirstResponder(previousResponder) }
        previousResponder = nil
        bar.removeFromSuperview()
    }

    @objc private func clearInput() {
        restoreFieldEditor()
        input.abortEditing()
        input.stringValue = ""
        clear.isHidden = true
        selectAll()
        publish("")
    }

    @objc private func commit() {
        guard confirm.isEnabled else { return }
        // Clicking the checkmark or outside the bar can end composition.
        if let editor = input.currentEditor() as? NSTextView, editor.hasMarkedText() {
            editor.unmarkText()
            publish(editor.string)
        }
        if icon.isHidden { closeWhenReady = true }
        else { finished?(true) }
    }

    func controlTextDidChange(_ notification: Notification) {
        // A keyboard layout switch can change marked text without committing a query.
        guard NSApp.currentEvent?.type != .flagsChanged, (input.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        let text = input.currentEditor()?.string ?? input.stringValue
        guard text.isEmpty || !text.unicodeScalars.allSatisfy(CharacterSet.controlCharacters.contains) else { return }
        publish(text)
    }

    private func publish(_ text: String) {
        guard text != lastQuery else { return }
        lastQuery = text
        clear.isHidden = text.isEmpty
        changed?(text)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            commit()
        case #selector(NSResponder.cancelOperation(_:)):
            finished?(false)
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            break
        default: return false
        }
        return true
    }
}
