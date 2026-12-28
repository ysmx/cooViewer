import SwiftUI

// The nib controls hold the modal editing session. Only PreferenceController
// translates their selections, tags and inverted flags into stored values.
@available(macOS 13, *)
@MainActor @objcMembers final class PreferencesSession: NSObject, ObservableObject {
	weak var tabs: NSTabView!
	var reopen, rememberPosition, rememberChanges, spreads: NSButton!
	var resume, direction, sortField, sortOrder, enlargement: NSPopUpButton!
	var folderView, imageScope, loop, previous: NSPopUpButton!
	var recentCount, singleWidth, interval: NSTextField!
	var slider: NSSlider!

	@nonobjc @Published fileprivate var page = PreferencesPage.general

	private var originalGeneral: NSView?

	func refresh() { objectWillChange.send() }
	func selectionChanged() {
		guard let key = tabs.selectedTabViewItem?.identifier as? String,
			  let selection = PreferencesPage(rawValue: key) else { return }
		page = selection
	}

	@nonobjc fileprivate func select(_ next: PreferencesPage) {
		tabs.selectTabViewItem(withIdentifier: next.rawValue)
	}

	func install(in panel: NSPanel) {
		guard let content = panel.contentView else { return }
		let original = tabs.tabViewItems
		let selected = tabs.selectedTabViewItem
		originalGeneral = original[0].view
		tabs.tabViewType = .noTabsNoBorder
		tabs.drawsBackground = false
		tabs.translatesAutoresizingMaskIntoConstraints = false
		for (item, page) in zip(original.dropFirst(), [PreferencesPage.appearance, .input, .advanced]) {
			item.identifier = page.rawValue
			if page != .input, let pane = item.view {
				let size = pane.frame.size
				let host = NSHostingView(rootView: ScrollView {
					LegacyPane(pane: pane)
						.frame(width: size.width, height: size.height)
						.frame(maxWidth: .infinity)
						.padding(.vertical, 8)
				})
				host.sizingOptions = []
				item.view = host
			}
		}
		for field in [recentCount!, singleWidth!, interval!] {
			field.removeFromSuperview()
			field.controlSize = .regular
			field.font = .systemFont(ofSize: NSFont.systemFontSize)
		}
		for (index, page) in [PreferencesPage.general, .reading, .folders].enumerated() {
			let item = NSTabViewItem(identifier: page.rawValue)
			item.label = NSLocalizedString(page.rawValue, comment: "")
			let host = NSHostingView(rootView: PreferencesForm(session: self, page: page))
			host.sizingOptions = []
			item.view = host
			tabs.insertTabViewItem(item, at: index)
		}
		tabs.removeTabViewItem(original[0])
		if let selected, selected !== original[0] { tabs.selectTabViewItem(selected) }
		else { select(.general) }
		selectionChanged()

		panel.styleMask.insert(.resizable)
		panel.contentMinSize = NSSize(width: 800, height: 400)
		panel.setContentSize(NSSize(width: 860, height: 580))
		let sidebar = NSHostingView(rootView: PreferencesSidebar(session: self))
		sidebar.sizingOptions = []
		sidebar.translatesAutoresizingMaskIntoConstraints = false
		content.addSubview(sidebar)
		let separator = NSBox()
		separator.boxType = .separator
		separator.translatesAutoresizingMaskIntoConstraints = false
		content.addSubview(separator)
		NSLayoutConstraint.activate([
			sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			sidebar.widthAnchor.constraint(equalToConstant: 184),
			sidebar.topAnchor.constraint(equalTo: content.topAnchor),
			sidebar.bottomAnchor.constraint(equalTo: separator.topAnchor),
			tabs.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
			tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			tabs.topAnchor.constraint(equalTo: content.topAnchor),
			tabs.bottomAnchor.constraint(equalTo: separator.topAnchor),
			separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			separator.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52)
		])
		panel.center()
	}
}

@available(macOS 13, *)
private enum PreferencesPage: String, CaseIterable {
	case general = "General", reading = "Viewing", folders = "Folders and Navigation"
	case appearance = "Appearance", input = "Input", advanced = "Advanced"

	var icon: String {
		switch self {
		case .general: return "gearshape"
		case .reading: return "book"
		case .folders: return "folder"
		case .appearance: return "circle.lefthalf.filled"
		case .input: return "keyboard"
		case .advanced: return "slider.horizontal.3"
		}
	}
}

@available(macOS 13, *)
private struct PreferencesSidebar: View {
	@ObservedObject var session: PreferencesSession

	var body: some View {
		HStack(spacing: 0) {
			List(PreferencesPage.allCases, id: \.self, selection: Binding(
				get: { session.page },
				set: { if let page = $0 { session.select(page) } }
			)) { page in
				Label(LocalizedStringKey(page.rawValue), systemImage: page.icon)
					.padding(.vertical, 4)
			}
			.listStyle(.sidebar)
			Divider()
		}
	}
}

@available(macOS 13, *)
private struct PreferencesForm: View {
	@ObservedObject var session: PreferencesSession
	let page: PreferencesPage

	var body: some View {
		Form {
			switch page {
			case .general:
				Section("History and Resume") {
					toggle(session.reopen)
					toggle(session.rememberPosition)
					menu("Resume Reading", session.resume)
					number("Recent items", session.recentCount)
				}
				Section("Slideshow") {
					LabeledContent("Interval (seconds)") {
						Slider(value: value(session.interval, \.doubleValue),
							in: session.slider.minValue...session.slider.maxValue, step: 0.1)
							.frame(maxWidth: 240)
						field(session.interval, label: "Interval (seconds)")
					}
				}
			case .reading:
				Section("Reading Direction and Spreads") {
					menu("Reading Direction", session.direction)
					toggle(session.spreads)
					toggle(session.rememberChanges)
				}
				Section("Input.Display") {
					menu("Maximum enlargement", session.enlargement)
					number("Single page when wider than (px at 1000 px height)", session.singleWidth)
				}
			case .folders:
				Section("Folder contents") {
					menu("Initial folder view", session.folderView)
					menu("Image range", session.imageScope)
				}
				Section("Sort Order") {
					menu("Sort By", session.sortField)
					menu("Order", session.sortOrder)
				}
				Section("Navigation") {
					menu("At the first or last item", session.loop)
					menu("Scrolling to the previous item", session.previous)
				}
			default: EmptyView()
			}
		}
		.formStyle(.grouped)
	}

	private func value<T>(_ field: NSTextField, _ key: ReferenceWritableKeyPath<NSTextField, T>) -> Binding<T> {
		Binding(get: { field[keyPath: key] }, set: {
			session.objectWillChange.send()
			field[keyPath: key] = $0
		})
	}

	private func field(_ control: NSTextField, label: LocalizedStringKey) -> some View {
		PreferenceNumberField(field: control).frame(width: 80, height: 24).accessibilityLabel(Text(label))
	}

	private func number(_ label: LocalizedStringKey, _ control: NSTextField) -> some View {
		LabeledContent { field(control, label: label) } label: { Text(label) }
	}

	private func toggle(_ control: NSButton) -> some View {
		Toggle(control.title, isOn: Binding(get: { control.state == .on }, set: {
			session.objectWillChange.send()
			control.state = $0 ? .on : .off
		}))
	}

	private func menu(_ label: LocalizedStringKey, _ control: NSPopUpButton) -> some View {
		Picker(label, selection: Binding(get: { control.indexOfSelectedItem }, set: {
			session.objectWillChange.send()
			control.selectItem(at: $0)
		})) {
			ForEach(control.itemTitles.indices, id: \.self) { Text(control.itemTitles[$0]) }
		}
	}
}

// Use the original formatter and field editor so OK commits synchronously,
// even when the user has not pressed Return.
private struct PreferenceNumberField: NSViewRepresentable {
	let field: NSTextField
	func makeNSView(context: Context) -> NSTextField { field }
	func updateNSView(_ nsView: NSTextField, context: Context) {}
}

private struct LegacyPane: NSViewRepresentable {
	let pane: NSView
	func makeNSView(context: Context) -> NSView { pane }
	func updateNSView(_ nsView: NSView, context: Context) {}
}
