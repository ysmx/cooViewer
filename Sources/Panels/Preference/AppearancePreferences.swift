import SwiftUI

@available(macOS 13, *)
@MainActor @objcMembers final class IndicatorControls: NSObject {
	var show, autoHide, fontButton: NSButton!
	var textColor, background, border: NSPopUpButton!
	var preview: NSTextField!
	var reset: (() -> Void)!
}

@available(macOS 13, *)
@MainActor @objcMembers final class AppearanceControls: NSObject {
	let number = IndicatorControls()
	let bar = IndicatorControls()
	var background, shelfColumns, thumbnailColumns, thumbnailRows, readColor: NSPopUpButton!
	var syncBackground, fitOriginal, hideMenu, showThumbnails, barThumbnails: NSButton!
	var loupeSize, loupeRate: NSTextField!
	var position, resetPosition: (() -> Void)!

	// Move the controls that use AppKit panels or formatter validation into the form.
	func prepare() {
		for indicator in [number, bar] {
			indicator.preview.removeFromSuperview()
			indicator.preview.setContentHuggingPriority(.defaultLow, for: .vertical)
			indicator.preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		}
		let controls: [NSControl] = [
			background, loupeSize, loupeRate, readColor,
			number.textColor, number.background, number.border, number.fontButton,
			bar.textColor, bar.background, bar.border, bar.fontButton
		]
		for control in controls {
			control.removeFromSuperview()
			control.controlSize = .regular
			control.font = .systemFont(ofSize: NSFont.systemFontSize)
		}
	}
}

@available(macOS 13, *)
struct AppearancePreferences: View, PreferenceRows {
	@ObservedObject var session: PreferencesSession
	private var controls: AppearanceControls { session.appearance }
	private enum Pane { case view, numbers, bar }
	@State private var pane = Pane.view

	var body: some View {
		VStack(spacing: 0) {
			Picker("Appearance", selection: $pane) {
				Text("Appearance.View").tag(Pane.view)
				Text("Appearance.Numbers").tag(Pane.numbers)
				Text("Appearance.Navigation Bar").tag(Pane.bar)
			}
			.labelsHidden()
			.pickerStyle(.segmented)
			.frame(maxWidth: 360)
			.padding(.top, 16)
			.padding(.bottom, 8)

			Form {
				if pane == .view {
					display
				} else {
					indicator(pane == .numbers ? controls.number : controls.bar)
				}
			}
			.formStyle(.grouped)
			.id(pane)
		}
	}

	@ViewBuilder private var display: some View {
		Section {
			color("Appearance.Background", controls.background)
			toggle(controls.syncBackground)
			toggle(controls.hideMenu)
			toggle(controls.fitOriginal)
			toggle(controls.showThumbnails)
		}
		Section("Appearance.Layout") {
			menu("Folder Browser slots", controls.shelfColumns)
			menu("Thumbnail columns", controls.thumbnailColumns)
			menu("Thumbnail rows", controls.thumbnailRows)
		}
		Section("Appearance.Loupe") {
			number("Appearance.Size (px)", controls.loupeSize)
			number("Appearance.Magnification", controls.loupeRate)
		}
	}

	@ViewBuilder private func indicator(_ item: IndicatorControls) -> some View {
		Section {
			toggle(item.show)
			toggle(item.autoHide)
			if pane == .bar { toggle(controls.barThumbnails) }
		}
		Section {
			IndicatorPreview(field: item.preview)
				.frame(maxWidth: .infinity)
				.frame(height: 40)
				.clipShape(RoundedRectangle(cornerRadius: 6))
			LabeledContent("Appearance.Font") {
				PreferenceControl(control: item.fontButton).frame(width: 220, height: 26)
			}
			color("Appearance.Text color", item.textColor)
			color("Appearance.Background", item.background)
			color("Appearance.Border color", item.border)
			if pane == .bar { color("Appearance.Read portion", controls.readColor) }
			Button("Appearance.Reset appearance") {
				item.reset()
				session.refresh()
			}
		}
		Section {
			HStack {
				Button("Appearance.Position and Bar Size…") { controls.position() }
				Spacer()
				Button("Appearance.Reset position and bar size") { controls.resetPosition() }
			}
		}
	}

	private func color(_ title: LocalizedStringKey, _ button: NSPopUpButton) -> some View {
		LabeledContent(title) {
			PreferenceControl(control: button).frame(width: 148, height: 26)
				.accessibilityLabel(Text(title))
		}
	}
}

@available(macOS 13, *)
private struct IndicatorPreview: NSViewRepresentable {
	let field: NSTextField
	func makeNSView(context: Context) -> NSTextField { field }
	func updateNSView(_ nsView: NSTextField, context: Context) {}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
		proposal.replacingUnspecifiedDimensions(by: nsView.intrinsicContentSize)
	}
}
