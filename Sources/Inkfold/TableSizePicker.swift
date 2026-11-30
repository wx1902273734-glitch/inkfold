import SwiftUI

@MainActor
private final class TableSizeSelection: ObservableObject {
    @Published var size = MarkdownTableSize(columns: 3, rows: 3)
}

struct TableSizePicker: View {
    let insert: (MarkdownTableSize) -> Void
    @StateObject private var selection = TableSizeSelection()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        VStack(alignment: .leading, spacing: 10) {
            PanelLabel(title: "插入表格", value: "\(selection.size.columns) 列 × \(selection.size.rows) 行")
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(1...6, id: \.self) { row in
                    GridRow {
                        ForEach(1...6, id: \.self) { column in
                            let option = MarkdownTableSize(columns: column, rows: row)
                            let isFilled = column <= selection.size.columns && row <= selection.size.rows
                            Button {
                                insert(option)
                            } label: {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(isFilled ? InkfoldPalette.accent.opacity(dark ? 0.32 : 0.14)
                                          : Color.primary.opacity(dark ? 0.10 : 0.05))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4)
                                            .strokeBorder(isFilled ? InkfoldPalette.selected(dark).opacity(0.55)
                                                          : Color.primary.opacity(0.09), lineWidth: isFilled ? 1 : 0.5)
                                    }
                                    .frame(width: 28, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in if hovering { selection.size = option } }
                            .accessibilityLabel(option.title)
                        }
                    }
                }
            }
            Text("表头计入行数")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 2)
        }
        .padding(12)
    }
}
