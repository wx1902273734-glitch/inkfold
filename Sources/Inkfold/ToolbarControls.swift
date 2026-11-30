import SwiftUI

enum ToolbarPanel: String {
    case format, table, display, share
}

/// Toolbar button that stays highlighted while its panel is open, so the native toolbar shows the expanded state.
struct ToolbarPanelToggle<Panel: View>: View {
    let panel: ToolbarPanel
    let title: String
    /// Two-character caption shown under the icon in "Icon and Text" mode; equal captions keep the items evenly spaced.
    var caption: String?
    let symbol: String
    @Binding var open: ToolbarPanel?
    @ViewBuilder let content: () -> Panel

    var body: some View {
        let presented = Binding(
            get: { open == panel },
            set: { value in
                if value { open = panel } else if open == panel { open = nil }
            }
        )
        Toggle(isOn: presented) {
            Label {
                Text(caption ?? title)
            } icon: {
                // "textformat" switches to a localized glyph (格式) under Chinese; keep the Latin Aa.
                Image(systemName: symbol)
                    .environment(\.locale, Locale(identifier: "en"))
            }
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .tint(InkfoldPalette.accent)
        .accessibilityLabel(title)
        .help(title)
        .accessibilityIdentifier("inkfold.toolbar.\(panel.rawValue)")
        .popover(isPresented: presented, arrowEdge: .bottom) {
            content()
        }
    }
}

@MainActor
final class PointerHover: ObservableObject {
    @Published var hovering = false
}

enum InkfoldPalette {
    static let accent = Color(red: 0.25, green: 0.53, blue: 0.44)
    static let markdown = Color(red: 0.33, green: 0.51, blue: 0.74)

    static func selected(_ dark: Bool) -> Color {
        dark ? Color(red: 0.64, green: 0.85, blue: 0.78) : Color(red: 0.19, green: 0.40, blue: 0.35)
    }
}

struct ToolbarControlStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        PanelHitArea(label: configuration.label, pressed: configuration.isPressed, active: active)
    }
}

private struct PanelHitArea<Label: View>: View {
    let label: Label
    let pressed: Bool
    let active: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var pointer = PointerHover()

    var body: some View {
        let dark = colorScheme == .dark
        label
            .foregroundStyle(active ? InkfoldPalette.selected(dark) : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(pressed ? Color.primary.opacity(0.15)
                          : active ? InkfoldPalette.accent.opacity(dark ? 0.32 : 0.14)
                          : pointer.hovering && isEnabled ? Color.primary.opacity(dark ? 0.12 : 0.075) : Color.clear)
            }
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(Rectangle())
            .onHover { pointer.hovering = $0 }
    }
}

/// Compact segmented control used inside panels; each option can carry its own font.
struct PanelSegment<Value: Hashable>: View {
    let options: [(value: Value, title: String, font: Font)]
    let selection: Value?
    let choose: (Value) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let selected = option.value == selection
                Button {
                    choose(option.value)
                } label: {
                    Text(option.title)
                        .font(option.font.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(dark ? Color.white.opacity(0.17) : Color.white)
                                    .shadow(color: .black.opacity(dark ? 0.4 : 0.12), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PanelSegmentStyle(selected: selected))
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(dark ? 0.12 : 0.065)))
    }
}

private struct PanelSegmentStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SegmentHover(label: configuration.label, pressed: configuration.isPressed, selected: selected)
    }
}

private struct SegmentHover<Label: View>: View {
    let label: Label
    let pressed: Bool
    let selected: Bool
    @StateObject private var pointer = PointerHover()

    var body: some View {
        label
            .foregroundStyle(.primary)
            .background {
                if !selected && (pointer.hovering || pressed) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(pressed ? 0.12 : 0.06))
                }
            }
            .onHover { pointer.hovering = $0 }
    }
}

struct PanelLabel: View {
    let title: String
    var value: String? = nil

    var body: some View {
        HStack {
            Text(title).fontWeight(.semibold)
            Spacer(minLength: 8)
            if let value { Text(value).monospacedDigit() }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }
}

struct ToolbarMenuPanel<Content: View>: View {
    var width: CGFloat = 282
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2, content: content)
            .padding(6)
            .frame(width: width)
            .focusSection()
    }
}

struct ToolbarMenuRow: View {
    let title: String
    let icon: String
    var value: String? = nil
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 13))
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
        }
        .buttonStyle(ToolbarControlStyle(active: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct InkfoldFormatActionKey: FocusedValueKey {
    typealias Value = (PreviewFormat) -> Void
}

extension FocusedValues {
    var inkfoldFormatAction: ((PreviewFormat) -> Void)? {
        get { self[InkfoldFormatActionKey.self] }
        set { self[InkfoldFormatActionKey.self] = newValue }
    }
}
