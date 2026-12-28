import SwiftUI

@available(macOS 13, *)
@MainActor @objcMembers final class IndicatorControls: NSObject {
	var show, autoHide, fontButton: NSButton!
	var textColor, background, border: COColorPopUpButton!
	var preview: NSTextField!
	var resetButton: NSButton!
}

@available(macOS 13, *)
@MainActor @objcMembers final class AppearanceControls: NSObject {
	let number = IndicatorControls()
	let bar = IndicatorControls()
	var shelfColumns, thumbnailColumns, thumbnailRows: NSPopUpButton!
	var background, readColor: COColorPopUpButton!
	var syncBackground, fitOriginal, hideMenu, showThumbnails, barThumbnails: NSButton!
	var loupeSize, loupeRate: NSTextField!
	var position, resetPosition: (() -> Void)!

	@nonobjc private var colorChanges: [NSKeyValueObservation] = []

	// Move the controls that use AppKit panels or formatter validation into the form.
	// Color panels change these buttons outside SwiftUI, so the previews observe them.
	@nonobjc func prepare(colorChanged: @escaping @MainActor () -> Void) {
		let colors: [COColorPopUpButton] = [
			background, readColor, number.textColor, number.background, number.border,
			bar.textColor, bar.background, bar.border
		]
		colorChanges = colors.map { button in
			button.observe(\.currentColor) { _, _ in MainActor.assumeIsolated { colorChanged() } }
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
	let page: PreferencesPage
	@State private var barHoverX: CGFloat?
	private var controls: AppearanceControls { session.appearance }

	var body: some View {
		Form {
			switch page {
			case .numbers:
				indicator("Appearance.Numbers", controls.number)
			case .navigationBar:
				indicator("Appearance.Navigation Bar", controls.bar)
			default:
				display
				layout
				Section {
					LabeledContent("Appearance.Position and bar size") {
						HStack(spacing: 8) {
							Button("Appearance.Reset") { controls.resetPosition() }
								.accessibilityLabel(Text("Appearance.Reset position and bar size"))
							Button("Appearance.Change…") { controls.position() }
								.accessibilityLabel(Text("Appearance.Position and Bar Size…"))
						}
					}
				}
			}
		}
		.formStyle(.grouped)
	}

	private var display: some View {
		Section("Appearance.View") {
			related {
				LabeledContent("Appearance.Background") { color("Appearance.Background", controls.background) }
				toggle(controls.syncBackground)
			}
			toggle(controls.hideMenu)
			toggle(controls.fitOriginal)
			LabeledContent("Appearance.Loupe") {
				HStack(spacing: 8) {
					Text("Appearance.Size (px)")
					field(controls.loupeSize, label: "Appearance.Size (px)")
					Text("Appearance.Magnification").padding(.leading, 12)
					field(controls.loupeRate, label: "Appearance.Magnification")
				}
				.foregroundStyle(.primary)
			}
		}
	}

	private var layout: some View {
		Section("Appearance.Layout") {
			sampled {
				LayoutSample(columns: controls.shelfColumns.selectedItem?.tag ?? 1, rows: 1)
			} rows: {
				LabeledContent("Folder Browser") {
					dimension("Folder Browser slots", controls.shelfColumns, singular: "%ld slot", plural: "%ld slots")
				}
			}
			sampled {
				LayoutSample(columns: controls.thumbnailColumns.selectedItem?.tag ?? 1, rows: controls.thumbnailRows.selectedItem?.tag ?? 1)
			} rows: {
				LabeledContent("Thumbnails") {
					HStack(spacing: 8) {
						dimension("Thumbnail columns", controls.thumbnailColumns, singular: "%ld column", plural: "%ld columns")
						Text(verbatim: "×")
						dimension("Thumbnail rows", controls.thumbnailRows, singular: "%ld row", plural: "%ld rows")
					}
					.foregroundStyle(.primary)
				}
				toggle(controls.showThumbnails)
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
		let isBar = item === controls.bar
		return Section(title) {
			HStack(spacing: 16) {
				check(item.show)
				check(item.autoHide)
				if isBar { check(controls.barThumbnails) }
				Spacer()
				PreferenceControl(control: item.resetButton)
					.fixedSize()
					.accessibilityLabel(Text("Appearance.Reset appearance"))
			}
			VStack(spacing: 12) {
				if isBar {
					previewBackground { barPreview }
					Grid(horizontalSpacing: 24, verticalSpacing: 8) {
						GridRow {
							labeledColor("Appearance.Read portion", controls.readColor)
							labeledColor("Appearance.Background", item.background)
						}
						GridRow {
							labeledColor("Appearance.Border color", item.border)
							labeledColor("Appearance.Text color", item.textColor)
						}
					}
					fontPicker("Appearance.Destination font", item)
				} else {
					previewBackground { numberPreview(item) }
					fontPicker("Appearance.Font", item)
					Grid(horizontalSpacing: 24, verticalSpacing: 8) {
						GridRow {
							labeledColor("Appearance.Text color", item.textColor)
							labeledColor("Appearance.Background", item.background)
						}
						GridRow {
							labeledColor("Appearance.Border color", item.border)
							Color.clear.frame(height: 1).accessibilityHidden(true)
						}
					}
				}
			}
		}
	}

	private func fontPicker(_ title: LocalizedStringKey, _ item: IndicatorControls) -> some View {
		LabeledContent(title) {
			PreferenceControl(control: item.fontButton).frame(width: 220, height: 26)
		}
	}

	private func numberPreview(_ item: IndicatorControls, destination: Int? = nil) -> some View {
		let font = item.preview.font ?? .systemFont(ofSize: NSFont.systemFontSize)
		let text = destination.map { String($0) } ?? item.preview.stringValue
		let size = (text as NSString).size(withAttributes: [.font: font])
		let width = max(destination == nil ? 280 : 56, ceil(size.width) + 24)
		return Text(verbatim: text)
			.font(Font(font))
			.lineLimit(1)
			.minimumScaleFactor(0.01)
			.foregroundStyle(shade(item.textColor))
			.padding(.horizontal, 10)
			.frame(maxWidth: width)
			.frame(height: min(84, max(destination == nil ? 40 : 28, ceil(size.height) + 8)))
			.background(shade(item.background))
			.clipShape(RoundedRectangle(cornerRadius: 6))
			.overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(shade(item.border)))
	}

	private var barPreview: some View {
		let bar = controls.bar
		let fromLeft = session.direction.indexOfSelectedItem == 1
		let font = bar.preview.font ?? .systemFont(ofSize: NSFont.systemFontSize)
		let height = min(84, max(28, ceil(("345" as NSString).size(withAttributes: [.font: font]).height) + 8))
		return GeometryReader { geometry in
			let width = geometry.size.width
			Capsule()
				.fill(shade(bar.background))
				.overlay(alignment: fromLeft ? .leading : .trailing) {
					shade(controls.readColor).frame(width: width * 0.6)
				}
				.clipShape(Capsule())
				.overlay(Capsule().strokeBorder(shade(bar.border)))
				.frame(height: 12)
				.frame(maxHeight: .infinity, alignment: .bottom)
			if let x = barHoverX, width > 0 {
				let fraction = min(1, max(0, x / width))
				let page = 1 + min(344, Int((fromLeft ? fraction : 1 - fraction) * 345))
				let inset = min(width / 2, max(28, ceil(("888" as NSString).size(withAttributes: [.font: font]).width) / 2 + 12))
				numberPreview(bar, destination: page)
					.position(x: min(width - inset, max(inset, x)), y: height / 2)
			}
		}
		.frame(height: height + 16)
		.contentShape(Rectangle())
		.onContinuousHover { phase in
			switch phase {
			case .active(let location): barHoverX = location.x
			case .ended: barHoverX = nil
			}
		}
	}

	private func previewBackground<Content: View>(@ViewBuilder content: () -> Content) -> some View {
		content()
			.padding(12)
			.frame(maxWidth: .infinity)
			.background(shade(controls.background))
			.clipShape(RoundedRectangle(cornerRadius: 8))
			.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
			.environment(\.layoutDirection, .leftToRight)
			.accessibilityHidden(true)
	}

	private func shade(_ button: COColorPopUpButton) -> Color {
		Color(nsColor: button.currentColor ?? .clear)
	}

	private func labeledColor(_ title: LocalizedStringKey, _ button: COColorPopUpButton) -> some View {
		HStack(spacing: 8) {
			Text(title)
			Spacer(minLength: 0)
			color(title, button)
		}
		.frame(maxWidth: .infinity)
	}

	private func color(_ title: LocalizedStringKey, _ button: COColorPopUpButton) -> some View {
		PreferenceControl(control: button)
			.frame(width: 148, height: 26)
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
	}
}
