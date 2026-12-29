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
	let appearance = AppearanceControls()

	@nonobjc @Published fileprivate var page = PreferencesPage.general

	// The Objective-C controller has non-retaining outlets into both nib panes.
	private var originalGeneral, originalAppearance: NSView?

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
			if page == .appearance {
				originalAppearance = item.view
				appearance.prepare { [weak self] in self?.refresh() }
				let host = NSHostingView(rootView: AppearancePreferences(session: self, page: .appearance))
				host.sizingOptions = []
				item.view = host
			} else if page == .advanced, let pane = item.view {
				let size = pane.frame.size
				let host = NSHostingView(rootView: ScrollView {
					PreferenceControl(control: pane)
						.frame(width: size.width, height: size.height)
						.frame(maxWidth: .infinity)
						.padding(.vertical, 8)
				})
				host.sizingOptions = []
				item.view = host
			}
		}
		for page in [PreferencesPage.numbers, .navigationBar] {
			let item = NSTabViewItem(identifier: page.rawValue)
			item.label = NSLocalizedString(page.rawValue, comment: "")
			let host = NSHostingView(rootView: AppearancePreferences(session: self, page: page))
			host.sizingOptions = []
			item.view = host
			tabs.insertTabViewItem(item, at: tabs.indexOfTabViewItem(original[2]))
		}
		slider.removeFromSuperview()
		slider.controlSize = .regular
		slider.numberOfTickMarks = 0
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
		// Match System Settings while preserving the nib's 587-point detail area.
		let width: CGFloat = 740
		let sidebarWidth = width - 587
		panel.contentMinSize = NSSize(width: width, height: 400)
		panel.contentMaxSize = NSSize(width: width, height: .greatestFiniteMagnitude)
		panel.setContentSize(NSSize(width: width, height: 660))
		let sidebar = NSHostingView(rootView: PreferencesSidebar(session: self))
		sidebar.sizingOptions = []
		sidebar.translatesAutoresizingMaskIntoConstraints = false
		content.addSubview(sidebar)
		let title = NSHostingView(rootView: PreferencesTitle(session: self))
		title.sizingOptions = []
		title.translatesAutoresizingMaskIntoConstraints = false
		content.addSubview(title)
		let separator = NSBox()
		separator.boxType = .separator
		separator.translatesAutoresizingMaskIntoConstraints = false
		content.addSubview(separator)
		NSLayoutConstraint.activate([
			sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			sidebar.widthAnchor.constraint(equalToConstant: sidebarWidth),
			sidebar.topAnchor.constraint(equalTo: content.topAnchor),
			sidebar.bottomAnchor.constraint(equalTo: separator.topAnchor),
			tabs.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
			tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			title.leadingAnchor.constraint(equalTo: tabs.leadingAnchor),
			title.trailingAnchor.constraint(equalTo: tabs.trailingAnchor),
			title.topAnchor.constraint(equalTo: content.topAnchor),
			title.heightAnchor.constraint(equalToConstant: 40),
			tabs.topAnchor.constraint(equalTo: title.bottomAnchor),
			tabs.bottomAnchor.constraint(equalTo: separator.topAnchor),
			separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			separator.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52)
		])
		panel.center()
	}
}

@available(macOS 13, *)
enum PreferencesPage: String {
	case general = "General", reading = "Viewing", folders = "Folders and Navigation"
	case appearance = "Appearance", numbers = "Appearance.Numbers", navigationBar = "Appearance.Navigation Bar"
	case input = "Input", advanced = "Advanced"

	static let groups: [[PreferencesPage]] = [
		[.general, .reading, .folders],
		[.appearance, .numbers, .navigationBar],
		[.input, .advanced]
	]

	var color: Color {
		switch self {
		case .general: return .gray
		case .reading: return .orange
		case .folders: return .blue
		case .appearance: return .purple
		case .numbers: return .indigo
		case .navigationBar: return .green
		case .input: return .teal
		case .advanced: return .brown
		}
	}

	var icon: String {
		switch self {
		case .general: return "gearshape"
		case .reading: return "book.fill"
		case .folders: return "folder.fill"
		case .appearance: return "circle.lefthalf.filled"
		case .numbers: return "number"
		case .navigationBar: return "slider.horizontal.below.rectangle"
		case .input: return "keyboard"
		case .advanced: return "slider.horizontal.3"
		}
	}
}

@available(macOS 13, *)
private struct PreferencesTitle: View {
	@ObservedObject var session: PreferencesSession

	var body: some View {
		Text(LocalizedStringKey(session.page.rawValue))
			.font(.title2.bold())
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 20)
			.padding(.top, 8)
			.accessibilityAddTraits(.isHeader)
	}
}

@available(macOS 13, *)
private struct PreferencesSidebar: View {
	@ObservedObject var session: PreferencesSession

	var body: some View {
		HStack(spacing: 0) {
			List(selection: Binding(
				get: { session.page },
				set: { if let page = $0 { session.select(page) } }
			)) {
				ForEach(PreferencesPage.groups, id: \.self) { pages in
					Section {
						ForEach(pages, id: \.self) { page in
							HStack(spacing: 5) {
								Image(systemName: page.icon)
									.font(.system(size: 12, weight: .medium))
									.foregroundStyle(.white)
									.frame(width: 20, height: 20)
									.background(page.color.gradient, in: RoundedRectangle(cornerRadius: 5))
									.accessibilityHidden(true)
								Text(LocalizedStringKey(page.rawValue))
									.lineLimit(2)
									.allowsTightening(true)
							}
							.listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
							.tag(page)
						}
					}
				}
			}
			.listStyle(.sidebar)
			Divider()
		}
	}
}

@available(macOS 13, *)
private struct PreferencesForm: View, PreferenceRows {
	@ObservedObject var session: PreferencesSession
	let page: PreferencesPage

	var body: some View {
		Form {
			switch page {
			case .general:
				Section("History and Resume") {
					toggle(session.reopen)
					number("Recent items", session.recentCount)
					related {
						toggle(session.rememberPosition)
						menu("Resume Reading", session.resume)
					}
				}
				Section("Slideshow") {
					LabeledContent("Interval (seconds)") {
						HStack(spacing: 12) {
							PreferenceControl(control: session.slider)
								.frame(width: 280, height: 24)
								.accessibilityLabel(Text("Interval (seconds)"))
							field(session.interval, label: "Interval (seconds)")
						}
					}
				}
			case .reading:
				Section("Reading Direction and Spreads") {
					sampled {
						SpreadSample(leftToRight: session.direction.indexOfSelectedItem == 1, spread: session.spreads.state == .on)
					} rows: {
						menu("Reading Direction", session.direction)
						toggle(session.spreads)
					}
					LabeledContent("Single page at 1,000 px height") {
						HStack(spacing: 6) {
							Text("Width exceeds")
							field(session.singleWidth, label: "Single page when wider than (px at 1000 px height)")
							Text(verbatim: "px")
						}
						.foregroundStyle(.primary)
					}
					toggle(session.rememberChanges)
				}
				Section("Input.Display") {
					menu("Maximum enlargement", session.enlargement)
				}
			case .folders:
				Section("Folder contents") {
					menu("Initial folder view", session.folderView)
					menu("Image range", session.imageScope)
					LabeledContent("Sort Order") {
						HStack(spacing: 8) {
							choice("Sort By", session.sortField)
							choice("Order", session.sortOrder)
						}
					}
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
}

@available(macOS 13, *)
protocol PreferenceRows: View {
	var session: PreferencesSession { get }
}

@available(macOS 13, *)
extension PreferenceRows {
	// Dividers separate topics; settings that depend on each other share one row.
	func related<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
		VStack(spacing: 10) { rows() }
	}

	func sampled<Sample: View, Rows: View>(@ViewBuilder _ sample: () -> Sample,
										   @ViewBuilder rows: () -> Rows) -> some View {
		HStack(spacing: 14) {
			sample()
				.padding(5)
				.frame(width: 64, height: 48)
				.background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
				.accessibilityHidden(true)
			related(rows)
		}
	}

	func field(_ control: NSTextField, label: LocalizedStringKey) -> some View {
		PreferenceControl(control: control).frame(width: 80, height: 24).accessibilityLabel(Text(label))
	}

	func number(_ label: LocalizedStringKey, _ control: NSTextField) -> some View {
		LabeledContent { field(control, label: label) } label: { Text(label) }
	}

	func toggle(_ control: NSButton) -> some View {
		Toggle(control.title, isOn: Binding(get: { control.state == .on }, set: {
			session.objectWillChange.send()
			control.state = $0 ? .on : .off
		}))
	}

	func check(_ control: NSButton) -> some View {
		toggle(control).toggleStyle(.checkbox).fixedSize()
	}

	func choice(_ label: LocalizedStringKey, _ control: NSPopUpButton) -> some View {
		menu(label, control).labelsHidden().fixedSize()
	}

	func selection(_ control: NSPopUpButton) -> Binding<Int> {
		Binding(get: { control.indexOfSelectedItem }, set: {
			session.objectWillChange.send()
			control.selectItem(at: $0)
		})
	}

	func menu(_ label: LocalizedStringKey, _ control: NSPopUpButton) -> some View {
		Picker(label, selection: selection(control)) {
			ForEach(control.itemTitles.indices, id: \.self) { Text(control.itemTitles[$0]) }
		}
	}
}

@available(macOS 13, *)
private struct SpreadSample: View {
	let leftToRight: Bool
	let spread: Bool

	var body: some View {
		VStack(spacing: 3) {
			HStack(spacing: 1) {
				ForEach(spread ? (leftToRight ? [1, 2] : [2, 1]) : [1], id: \.self) { page in
					Text(verbatim: "\(page)")
						.font(.system(size: 11, weight: .medium))
						.foregroundStyle(.white)
						.frame(width: 19, height: 26)
						.background(Color.accentColor.opacity(0.75), in: RoundedRectangle(cornerRadius: 1.5))
				}
			}
			Image(systemName: leftToRight ? "arrow.right" : "arrow.left")
				.font(.system(size: 8, weight: .bold))
				.foregroundStyle(.secondary)
		}
	}
}

// Preserve AppKit target/action, formatter validation and synchronous edits on OK.
struct PreferenceControl<Control: NSView>: NSViewRepresentable {
	let control: Control
	func makeNSView(context: Context) -> Control { control }
	func updateNSView(_ nsView: Control, context: Context) {}
}
