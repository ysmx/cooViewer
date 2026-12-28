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
				appearance.prepare()
				let host = NSHostingView(rootView: AppearancePreferences(session: self))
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
				HStack(spacing: 5) {
					Image(systemName: page.icon)
						.frame(width: 16)
						.foregroundStyle(.secondary)
						.accessibilityHidden(true)
					Text(LocalizedStringKey(page.rawValue))
				}
				.padding(.vertical, 4)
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
					HStack {
						check(session.rememberPosition)
						Spacer()
						Text("Resume Reading")
						choice("Resume Reading", session.resume)
					}
				}
				Section("Slideshow") {
					LabeledContent("Interval (seconds)") {
						PreferenceControl(control: session.slider)
							.frame(maxWidth: 240).frame(height: 24)
							.accessibilityLabel(Text("Interval (seconds)"))
						field(session.interval, label: "Interval (seconds)")
					}
				}
			case .reading:
				Section("Reading Direction and Spreads") {
					HStack {
						Text("Reading Direction")
						choice("Reading Direction", session.direction)
						Spacer()
						check(session.spreads)
					}
					toggle(session.rememberChanges)
				}
				Section("Input.Display") {
					menu("Maximum enlargement", session.enlargement)
					LabeledContent("Single page at 1,000 px height") {
						HStack(spacing: 6) {
							Text("Width exceeds")
							field(session.singleWidth, label: "Single page when wider than (px at 1000 px height)")
							Text(verbatim: "px")
						}
					}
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

// Preserve AppKit target/action, formatter validation and synchronous edits on OK.
struct PreferenceControl<Control: NSView>: NSViewRepresentable {
	let control: Control
	func makeNSView(context: Context) -> Control { control }
	func updateNSView(_ nsView: Control, context: Context) {}
}
