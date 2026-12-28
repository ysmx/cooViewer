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

	var body: some View {
		Form {
			display
			indicator("Appearance.Numbers", controls.number)
			indicator("Appearance.Navigation Bar", controls.bar)
			Section("Appearance.Position and Size") {
				HStack {
					Button("Appearance.Position and Bar Size…") { controls.position() }
					Spacer()
					Button("Appearance.Reset position and bar size") { controls.resetPosition() }
				}
			}
		}
		.formStyle(.grouped)
	}

	@ViewBuilder private var display: some View {
		Section("Appearance.View") {
			HStack {
				Text("Appearance.Background")
				color("Appearance.Background", controls.background)
				Spacer()
				check(controls.syncBackground)
			}
			toggle(controls.hideMenu)
			toggle(controls.fitOriginal)
		}
		Section("Appearance.Layout") {
			HStack {
				LayoutSample(columns: controls.shelfColumns.selectedItem?.tag ?? 1, rows: 1)
				Text("Folder Browser")
				Spacer()
				dimension("Folder Browser slots", controls.shelfColumns, singular: "%ld slot", plural: "%ld slots")
			}
			HStack {
				LayoutSample(columns: controls.thumbnailColumns.selectedItem?.tag ?? 1, rows: controls.thumbnailRows.selectedItem?.tag ?? 1)
				Text("Thumbnails")
				Spacer()
				dimension("Thumbnail columns", controls.thumbnailColumns, singular: "%ld column", plural: "%ld columns")
				Text(verbatim: "×")
				dimension("Thumbnail rows", controls.thumbnailRows, singular: "%ld row", plural: "%ld rows")
			}
			toggle(controls.showThumbnails)
		}
		Section("Appearance.Loupe") {
			HStack {
				Text("Appearance.Size (px)")
				field(controls.loupeSize, label: "Appearance.Size (px)")
				Spacer()
				Text("Appearance.Magnification")
				field(controls.loupeRate, label: "Appearance.Magnification")
			}
		}
	}

	private func dimension(_ title: LocalizedStringKey, _ control: NSPopUpButton,
						   singular: String, plural: String) -> some View {
		Picker(title, selection: selection(control)) {
			ForEach(control.itemArray.indices, id: \.self) { index in
				let count = control.itemArray[index].tag
				Text(String.localizedStringWithFormat(NSLocalizedString(count == 1 ? singular : plural, comment: ""), count))
			}
		}
		.labelsHidden()
		.fixedSize()
	}

	private func indicator(_ title: LocalizedStringKey, _ item: IndicatorControls) -> some View {
		Section(title) {
			HStack(spacing: 16) {
				check(item.show)
				check(item.autoHide)
				if item === controls.bar { check(controls.barThumbnails) }
				Spacer()
				Button("Appearance.Reset appearance") {
					item.reset()
					session.refresh()
				}
			}
			VStack(spacing: 10) {
				HStack(spacing: 12) {
					IndicatorPreview(field: item.preview)
						.frame(maxWidth: .infinity)
						.frame(height: 40)
						.clipShape(RoundedRectangle(cornerRadius: 6))
					Text("Appearance.Font")
					PreferenceControl(control: item.fontButton).frame(width: 190, height: 26)
				}
				HStack(spacing: 10) {
					labeledColor("Appearance.Text color", item.textColor)
					labeledColor("Appearance.Background", item.background)
					labeledColor("Appearance.Border color", item.border)
					if item === controls.bar { labeledColor("Appearance.Read portion", controls.readColor) }
				}
			}
		}
	}

	private func labeledColor(_ title: LocalizedStringKey, _ button: NSPopUpButton) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(title)
			color(title, button)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func color(_ title: LocalizedStringKey, _ button: NSPopUpButton) -> some View {
		PreferenceControl(control: button)
			.frame(minWidth: 110, maxWidth: 148, minHeight: 26)
			.accessibilityLabel(Text(title))
	}
}

private struct LayoutSample: View {
	let columns: Int
	let rows: Int

	var body: some View {
		VStack(spacing: 2) {
			ForEach(0..<rows, id: \.self) { _ in
				HStack(spacing: 2) {
					ForEach(0..<columns, id: \.self) { _ in
						RoundedRectangle(cornerRadius: 1.5).fill(Color.accentColor.opacity(0.75))
					}
				}
			}
		}
		.frame(width: 44, height: 28)
		.padding(.trailing, 6)
		.accessibilityHidden(true)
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
