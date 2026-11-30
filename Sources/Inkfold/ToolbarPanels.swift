import SwiftUI

extension ContentWidth {
    var shortTitle: String {
        switch self {
        case .reading: "阅读"
        case .wide: "宽屏"
        case .fluid: "铺满"
        }
    }
}

extension PreviewFont {
    var shortTitle: String {
        switch self {
        case .serif: "衬线"
        case .system: "黑体"
        case .songti: "宋体"
        case .kaiti: "楷体"
        case .mono: "等宽"
        }
    }

    var sample: Font {
        switch self {
        case .serif, .songti: .custom("Songti SC", size: 12.5)
        case .system: .system(size: 12.5)
        case .kaiti: .custom("Kaiti SC", size: 13)
        case .mono: .system(size: 12, design: .monospaced)
        }
    }
}

extension EditorFont {
    var shortTitle: String {
        switch self {
        case .mono: "等宽"
        case .system: "黑体"
        case .songti: "宋体"
        case .kaiti: "楷体"
        }
    }

    var sample: Font {
        switch self {
        case .mono: .system(size: 12, design: .monospaced)
        case .system: .system(size: 12.5)
        case .songti: .custom("Songti SC", size: 12.5)
        case .kaiti: .custom("Kaiti SC", size: 13)
        }
    }
}

enum HeadingLevel {
    /// Heading level of the source line containing `location`; 0 means body text.
    static func at(_ location: Int, in text: String) -> Int {
        let source = text as NSString
        guard location >= 0, location <= source.length else { return 0 }
        let line = source.substring(with: source.lineRange(for: NSRange(location: location, length: 0)))
        guard let match = line.range(of: #"^[\t ]{0,3}#{1,6}(?=[\t ]|$)"#, options: .regularExpression) else { return 0 }
        return line[match].filter { $0 == "#" }.count
    }
}

struct FormatPanel: View {
    let headingLevel: Int
    let isAvailable: (PreviewFormat) -> Bool
    let isApplied: (PreviewFormat) -> Bool
    let format: (PreviewFormat) -> Void
    let command: (EditorCommandKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 2) {
                inline(.bold, help: "加粗 ⌘B") { Text("B").font(.system(size: 15, weight: .bold)) }
                inline(.italic, help: "斜体 ⌘I") { Text("I").font(.custom("Georgia-Italic", size: 16)) }
                inline(.strike, help: "删除线") { Text("S").font(.system(size: 15)).strikethrough() }
                inline(.code, help: "行内代码") { Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 12.5)) }
                iconButton("link", help: "链接") {
                    command(.wrap(prefix: "[", suffix: "](https://)", placeholder: "链接文字"))
                }
                iconButton("photo", help: "图片语法") {
                    command(.wrap(prefix: "![", suffix: "]()", placeholder: "图片说明"))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                PanelLabel(title: "标题级别", value: "当前行：" + (headingLevel == 0 ? "正文" : "H\(headingLevel)"))
                PanelSegment(
                    options: [(0, "正文", Font.system(size: 12.5))]
                        + (1...6).map { ($0, "H\($0)", Font.system(size: 12, design: .monospaced)) },
                    selection: headingLevel
                ) { level in
                    command(.heading(level))
                }
            }

            Divider().padding(.horizontal, 2)

            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    block("-", "无序列表") { format(.unordered) }
                        .disabled(!isAvailable(.unordered))
                    block("1.", "有序列表") { format(.ordered) }
                        .disabled(!isAvailable(.ordered))
                }
                GridRow {
                    block("[ ]", "任务列表") { command(.prefixLines("- [ ] ")) }
                    block(">", "引用") { command(.prefixLines("> ")) }
                }
                GridRow {
                    block("```", "代码块") { command(.wrap(prefix: "```\n", suffix: "\n```", placeholder: "code")) }
                    block("---", "分隔线") { command(.insert("\n---\n")) }
                }
            }
        }
        .padding(12)
        .frame(width: 304)
        .focusSection()
    }

    private func inline<Glyph: View>(_ action: PreviewFormat, help: String, @ViewBuilder glyph: () -> Glyph) -> some View {
        Button { format(action) } label: {
            glyph().frame(maxWidth: .infinity).frame(height: 32)
        }
        .buttonStyle(ToolbarControlStyle(active: isApplied(action)))
        .disabled(!isAvailable(action))
        .help(help)
        .accessibilityLabel(action.title)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).frame(maxWidth: .infinity).frame(height: 32)
        }
        .buttonStyle(ToolbarControlStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    private func block(_ marker: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(marker)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(InkfoldPalette.markdown)
                    .frame(width: 26, alignment: .leading)
                    .accessibilityHidden(true)
                Text(title).font(.system(size: 13))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
        }
        .buttonStyle(ToolbarControlStyle())
        .accessibilityLabel(title)
    }
}

struct DisplayPanel: View {
    @Binding var editorWidth: ContentWidth
    @Binding var previewWidth: ContentWidth
    @Binding var previewFont: PreviewFont
    @Binding var editorFont: EditorFont
    @Binding var paper: Paper
    @Binding var texture: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                PanelLabel(title: "纸张", value: paper.title)
                HStack(spacing: 0) {
                    ForEach(Paper.allCases) { item in
                        PaperSwatch(paper: item, selected: item == paper) { paper = item }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("纸张纹理").font(.system(size: 13))
                    Spacer(minLength: 8)
                    Toggle("纸张纹理", isOn: $texture)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(InkfoldPalette.accent)
                        .labelsHidden()
                }
                Text("宣纸、牛皮纸和暖夜带纹理，其余为纯色")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 2)
            Divider().padding(.horizontal, 2)
            widthRow("编辑区宽度", $editorWidth)
            widthRow("预览区宽度", $previewWidth)
            Divider().padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 6) {
                PanelLabel(title: "预览字体", value: previewFont.title)
                PanelSegment(options: PreviewFont.allCases.map { ($0, $0.shortTitle, $0.sample) },
                             selection: previewFont) { previewFont = $0 }
            }
            VStack(alignment: .leading, spacing: 6) {
                PanelLabel(title: "编辑字体", value: editorFont.title)
                PanelSegment(options: EditorFont.allCases.map { ($0, $0.shortTitle, $0.sample) },
                             selection: editorFont) { editorFont = $0 }
            }
        }
        .padding(12)
        .frame(width: 304)
        .focusSection()
    }

    private func widthRow(_ title: String, _ width: Binding<ContentWidth>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelLabel(title: title, value: width.wrappedValue.title)
            PanelSegment(options: ContentWidth.allCases.map { ($0, $0.shortTitle, Font.system(size: 12.5)) },
                         selection: width.wrappedValue) { width.wrappedValue = $0 }
        }
    }
}

private struct PaperSwatch: View {
    let paper: Paper
    let selected: Bool
    let choose: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var pointer = PointerHover()

    var body: some View {
        Button(action: choose) {
            PaperBackground(paper: paper, texture: true)
                .clipShape(Circle())
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.5) }
                .overlay {
                    if paper.isDark {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(0.08), radius: 0.75, y: 0.5)
                .padding(3)
                .overlay {
                    if selected { Circle().strokeBorder(InkfoldPalette.accent, lineWidth: 1.75) }
                }
                .scaleEffect(pointer.hovering && !selected ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { pointer.hovering = $0 }
        .help(paper.title)
        .accessibilityLabel(paper.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
