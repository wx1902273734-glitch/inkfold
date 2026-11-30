import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case edit
    case split
    case read

    var id: String { rawValue }

    var title: String {
        switch self {
        case .edit: "编辑"
        case .split: "分屏"
        case .read: "阅读"
        }
    }

    var symbol: String {
        switch self {
        case .edit: "square.and.pencil"
        case .split: "rectangle.split.2x1"
        case .read: "doc.richtext"
        }
    }
}

@MainActor
final class WorkspaceState: ObservableObject {
    @Published var selectedRange = NSRange(location: 0, length: 0)
    @Published var selectionRequest: NSRange?
    @Published var headingJump: HeadingJump?
    @Published var editCommand: EditorCommand?
    @Published var isExportingPDF = false
    @Published var previewSelection: PreviewTextSelection?
    @Published var previewRestoration: PreviewSelectionRestoration?
    @Published var tableLayouts: [String: TableLayout] = [:]
    @Published var openPanel: ToolbarPanel?
    @Published var jsonExpanded = false

    func replacePreviewText(
        in document: Binding<InkfoldDocument>, with text: String, selecting range: NSRange,
        undoSelection: NSRange, undoManager: UndoManager?, actionName: String
    ) {
        let previous = document.wrappedValue.text
        guard previous != text else { return }
        previewSelection = nil
        previewRestoration = PreviewSelectionRestoration(text: text, range: range)
        undoManager?.disableUndoRegistration()
        document.wrappedValue.text = text
        undoManager?.enableUndoRegistration()
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] state in
            MainActor.assumeIsolated {
                guard document.wrappedValue.text == text else { return }
                state.replacePreviewText(
                    in: document, with: previous, selecting: undoSelection, undoSelection: range,
                    undoManager: undoManager, actionName: actionName
                )
            }
        }
        undoManager?.setActionName(actionName)
    }

    func clearPreviewSelection() {
        if previewSelection != nil { previewSelection = nil }
        if previewRestoration != nil { previewRestoration = nil }
    }

    func replaceTableLayout(_ layout: TableLayout?, for key: String, fileURL: URL?, undoManager: UndoManager?) {
        let previous = tableLayouts[key]
        guard previous != layout else { return }
        tableLayouts[key] = layout
        TableLayoutPreferences.save(tableLayouts, document: fileURL)
        undoManager?.registerUndo(withTarget: self) { [weak undoManager] state in
            MainActor.assumeIsolated {
                state.replaceTableLayout(previous, for: key, fileURL: fileURL, undoManager: undoManager)
            }
        }
        undoManager?.setActionName("调整表格宽度")
    }
}

struct WorkspaceView: View {
    @Binding var document: InkfoldDocument
    let fileURL: URL?

    @AppStorage("workspaceMode") private var storedMode = WorkspaceMode.split.rawValue
    @AppStorage("showOutline") private var showOutline = true
    @AppStorage("editorContentWidth") private var storedEditorWidth = ContentWidth.reading.rawValue
    @AppStorage("previewContentWidth") private var storedPreviewWidth = ContentWidth.reading.rawValue
    @AppStorage("inkfoldDarkMode") private var legacyDark = false
    @AppStorage("paper") private var storedPaper = ""
    @AppStorage("paperTexture") private var paperTexture = true
    @AppStorage("previewFont") private var storedPreviewFont = PreviewFont.serif.rawValue
    @AppStorage("editorFont") private var storedEditorFont = EditorFont.mono.rawValue
    @AppStorage("documentZoom") private var documentZoom = 1.0

    @StateObject private var state = WorkspaceState()
    @Environment(\.undoManager) private var undoManager

    private var mode: WorkspaceMode {
        get { WorkspaceMode(rawValue: storedMode) ?? .split }
        nonmutating set { storedMode = newValue.rawValue }
    }

    private var editorWidth: ContentWidth {
        get { ContentWidth(rawValue: storedEditorWidth) ?? .reading }
        nonmutating set { storedEditorWidth = newValue.rawValue }
    }

    private var previewWidth: ContentWidth {
        get { ContentWidth(rawValue: storedPreviewWidth) ?? .reading }
        nonmutating set { storedPreviewWidth = newValue.rawValue }
    }

    private var previewFont: PreviewFont {
        get { PreviewFont(rawValue: storedPreviewFont) ?? .serif }
        nonmutating set { storedPreviewFont = newValue.rawValue }
    }

    private var editorFont: EditorFont {
        get { EditorFont(rawValue: storedEditorFont) ?? .mono }
        nonmutating set { storedEditorFont = newValue.rawValue }
    }

    private var paper: Paper {
        get { Paper.stored(storedPaper, legacyDark: legacyDark) }
        nonmutating set { storedPaper = newValue.rawValue }
    }

    private var zoom: Double {
        DocumentZoom.clamp(documentZoom)
    }

    private var kind: DocumentKind {
        DocumentKind(url: fileURL)
    }

    private var outline: [OutlineHeading] {
        kind.isJSON ? JSONInspection.cached(document.text, kind: kind).headings : OutlineParser.parse(document.text)
    }

    private var statistics: DocumentStatistics {
        DocumentStatistics.analyze(document.text)
    }

    private var html: String {
        MarkdownRenderer.page(
            text: document.text,
            theme: RenderTheme(paper: paper, texture: paperTexture, contentWidth: previewWidth, font: previewFont),
            tableLayouts: state.tableLayouts, kind: kind, expandAll: state.jsonExpanded
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if showOutline {
                    outlineSidebar
                    Divider()
                }
                workspace
            }
            Divider()
            statusBar
        }
        .background { PaperBackground(paper: paper, texture: paperTexture).ignoresSafeArea() }
        .background(FullScreenToolbarPaper(paper: paper, texture: paperTexture && paper.hasTexture))
        .preferredColorScheme(paper.isDark ? .dark : .light)
        .frame(minWidth: 760, minHeight: 520)
        .onChange(of: document.text, initial: false) { _, text in
            if state.previewRestoration?.text != text { state.clearPreviewSelection() }
        }
        .onChange(of: mode, initial: false) { _, layout in
            if layout == .edit { state.clearPreviewSelection() }
        }
        .onChange(of: fileURL, initial: true) { oldURL, newURL in
            if oldURL == nil, newURL != nil, !state.tableLayouts.isEmpty {
                TableLayoutPreferences.save(state.tableLayouts, document: newURL)
            } else {
                state.tableLayouts = TableLayoutPreferences.load(document: newURL)
            }
        }
        .toolbar { toolbarContent }
        .focusedSceneValue(\.inkfoldFormatAction, formatAction)
    }

    private var workspace: some View {
        Group {
            switch mode {
            case .edit:
                editorPane
            case .split:
                HSplitView {
                    editorPane.frame(minWidth: 320)
                    previewPane.frame(minWidth: 320)
                }
            case .read:
                previewPane
            }
        }
    }

    private var editorPane: some View {
        HStack(spacing: 0) {
            if editorWidth != .fluid { Spacer(minLength: 20) }
            MarkdownTextView(
                text: $document.text,
                selectedRange: $state.selectedRange,
                selectionRequest: $state.selectionRequest,
                editCommand: $state.editCommand,
                previewRange: state.previewSelection?.range ?? state.previewRestoration?.range,
                onEditorSelection: { state.clearPreviewSelection() },
                paper: paper,
                editorFont: editorFont,
                zoom: zoom,
                kind: kind
            )
            .frame(maxWidth: editorWidth.points ?? .infinity)
            if editorWidth != .fluid { Spacer(minLength: 20) }
        }
    }

    private var previewPane: some View {
        LivePreview(
            input: .init(text: document.text, theme: .init(paper: paper, texture: paperTexture, contentWidth: previewWidth, font: previewFont),
                         kind: kind, expandAll: state.jsonExpanded),
            directory: fileURL?.deletingLastPathComponent(),
            jump: state.headingJump,
            zoom: zoom,
            restoration: state.previewRestoration,
            onSelection: { selection in
                if state.previewSelection != selection { state.previewSelection = selection }
                if selection != nil || state.previewRestoration?.text != document.text {
                    if state.previewRestoration != nil { state.previewRestoration = nil }
                }
            },
            onFormat: { action, selection in
                guard state.previewSelection == selection else { return }
                applyFormat(action)
            },
            tableLayouts: state.tableLayouts,
            onTableLayout: { key, layout in
                state.replaceTableLayout(layout, for: key, fileURL: fileURL,
                                         undoManager: undoManager ?? NSApp.keyWindow?.undoManager)
            }
        )
            .background(workbenchColor)
    }

    private var outlineSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(fileURL?.deletingPathExtension().lastPathComponent ?? "未命名文档")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.top, 15)
                .padding(.bottom, 10)

            if outline.isEmpty {
                ContentUnavailableView(
                    kind.isJSON ? "暂无字段" : "暂无标题",
                    systemImage: kind.isJSON ? "curlybraces" : "text.badge.plus",
                    description: Text(kind.isJSON ? "JSON 有效后，顶层字段会列在这里" : "添加 # 标题后在这里导航")
                )
                .controlSize(.small)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(outline) { heading in
                            Button {
                                if mode != .read { state.selectionRequest = heading.range }
                                if mode != .edit { state.headingJump = HeadingJump(line: heading.id) }
                            } label: {
                                Text(heading.title)
                                    .font(.system(size: heading.level == 1 ? 13 : 12.5, weight: heading.level <= 2 ? .medium : .regular))
                                    .foregroundStyle(heading.level <= 2 ? .primary : .secondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, CGFloat(max(0, heading.level - 1)) * 12)
                                    .padding(.vertical, 5)
                                    .padding(.trailing, 8)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(width: 220)
        .background(sidebarColor)
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            if kind.isJSON {
                let inspection = JSONInspection.cached(document.text, kind: kind)
                Label(inspection.status, systemImage: inspection.isValid ? "checkmark.circle" : "exclamationmark.triangle.fill")
                    .foregroundStyle(inspection.isValid ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                    .lineLimit(1)
                Text("\(statistics.lines) 行")
            } else {
                Text("\(statistics.words) 字词")
                Text("\(statistics.characters) 字符")
                Text("\(statistics.lines) 行")
                if statistics.readingMinutes > 0 {
                    Text("约 \(statistics.readingMinutes) 分钟")
                }
            }
            Spacer()
            Text(cursorPosition)
            Divider()
                .frame(height: 14)
            zoomControl
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(sidebarColor)
    }

    private var cursorPosition: String {
        let prefix = (document.text as NSString).substring(to: min(state.selectedRange.location, (document.text as NSString).length))
        let lines = prefix.components(separatedBy: .newlines)
        return "行 \(lines.count)，列 \((lines.last?.count ?? 0) + 1)"
    }

    private var zoomControl: some View {
        HStack(spacing: 2) {
            Button {
                setZoom(DocumentZoom.adjusted(zoom, steps: -1))
            } label: {
                Image(systemName: "minus")
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("-", modifiers: .command)
            .disabled(zoom <= DocumentZoom.minimum)
            .help("缩小（⌘−）")

            Menu {
                ForEach(DocumentZoom.presets, id: \.self) { preset in
                    Button {
                        setZoom(preset)
                    } label: {
                        if DocumentZoom.percentage(zoom) == DocumentZoom.percentage(preset) {
                            Label("\(DocumentZoom.percentage(preset))%", systemImage: "checkmark")
                        } else {
                            Label("\(DocumentZoom.percentage(preset))%", systemImage: "magnifyingglass")
                        }
                    }
                }
                Divider()
                Button {
                    setZoom(1)
                } label: {
                    Label("恢复 100%", systemImage: "arrow.counterclockwise")
                }
                .keyboardShortcut("0", modifiers: .command)
            } label: {
                Text("\(DocumentZoom.percentage(zoom))%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 38, minHeight: 20)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .help("页面缩放；⌘0 恢复 100%")

            Button {
                setZoom(DocumentZoom.adjusted(zoom, steps: 1))
            } label: {
                Image(systemName: "plus")
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("+", modifiers: .command)
            .disabled(zoom >= DocumentZoom.maximum)
            .help("放大（⌘+）")
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("页面缩放 \(DocumentZoom.percentage(zoom))%")
    }

    private func setZoom(_ value: Double) {
        documentZoom = DocumentZoom.clamp(value)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) { showOutline.toggle() }
            } label: {
                Label("大纲", systemImage: "sidebar.left")
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel("大纲")
            .accessibilityValue(showOutline ? "已显示" : "已隐藏")
            .help(showOutline ? "隐藏大纲视图" : "显示大纲视图")
            .accessibilityIdentifier("inkfold.toolbar.outline")
        }
        ToolbarItem(placement: .principal) {
            Picker("显示模式", selection: Binding(get: { mode }, set: { mode = $0 })) {
                ForEach(WorkspaceMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // The toolbar fixes the height to match the round buttons; extra width gives each segment more room.
            .frame(width: 168)
            .help("编辑、分屏或阅读")
            .accessibilityIdentifier("inkfold.toolbar.mode")
        }
        if kind.isJSON {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    state.jsonExpanded.toggle()
                } label: {
                    Label(state.jsonExpanded ? "收起" : "全部展开",
                          systemImage: state.jsonExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                }
                .labelStyle(.iconOnly)
                .disabled(mode == .edit)
                .help(state.jsonExpanded ? "预览恢复默认折叠" : "预览展开全部节点")
                .accessibilityIdentifier("inkfold.toolbar.jsonExpand")
                Button {
                    formatJSON()
                } label: {
                    Label("格式化 JSON", systemImage: "curlybraces")
                }
                .labelStyle(.iconOnly)
                .help("格式化 JSON：两格缩进，保留字段顺序，中文不转义")
                .accessibilityIdentifier("inkfold.toolbar.jsonFormat")
            }
        } else {
        ToolbarItemGroup(placement: .primaryAction) {
            ToolbarPanelToggle(panel: .format, title: "格式", symbol: "textformat", open: $state.openPanel) {
                formatPanel
            }
            Button {
                state.openPanel = nil
                DispatchQueue.main.async { chooseImage() }
            } label: {
                Label("图片", systemImage: "photo")
            }
            .labelStyle(.iconOnly)
            .help("插入图片或文件")
            .accessibilityLabel("插入图片")
            .accessibilityIdentifier("inkfold.toolbar.image")
            ToolbarPanelToggle(panel: .table, title: "插入表格", caption: "表格", symbol: "tablecells", open: $state.openPanel) {
                TableSizePicker { size in
                    state.openPanel = nil
                    insertTable(size)
                }
            }
        }
        }
        if #available(macOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            ToolbarPanelToggle(panel: .display, title: "显示设置", caption: "显示", symbol: "slider.horizontal.3", open: $state.openPanel) {
                DisplayPanel(
                    editorWidth: Binding(get: { editorWidth }, set: { editorWidth = $0 }),
                    previewWidth: Binding(get: { previewWidth }, set: { previewWidth = $0 }),
                    previewFont: Binding(get: { previewFont }, set: { previewFont = $0 }),
                    editorFont: Binding(get: { editorFont }, set: { editorFont = $0 }),
                    paper: Binding(get: { paper }, set: { paper = $0 }),
                    texture: $paperTexture
                )
            }
            ToolbarPanelToggle(panel: .share, title: "分享与导出", caption: "分享", symbol: "square.and.arrow.up", open: $state.openPanel) {
                ToolbarMenuPanel(width: 220) {
                    ToolbarMenuRow(title: "导出 HTML…", icon: "chevron.left.forwardslash.chevron.right") {
                        state.openPanel = nil
                        DispatchQueue.main.async { exportHTML() }
                    }
                    ToolbarMenuRow(title: state.isExportingPDF ? "正在导出 PDF…" : "导出 PDF…", icon: "doc.richtext") {
                        state.openPanel = nil
                        DispatchQueue.main.async { exportPDF() }
                    }
                    .disabled(state.isExportingPDF)
                }
            }
        }
    }

    private var formatPanel: some View {
        let selection = state.previewSelection
        let location = selection?.range.location ?? state.previewRestoration?.range.location ?? state.selectedRange.location
        return FormatPanel(
            headingLevel: HeadingLevel.at(location, in: document.text),
            isAvailable: { action in
                selection.map { PreviewTextEdit.make(action, in: document.text, selection: $0) != nil } ?? true
            },
            isApplied: { selection?.mark == $0 },
            format: { action in
                state.openPanel = nil
                applyFormat(action)
            },
            command: { kind in
                state.openPanel = nil
                queue(kind)
            }
        )
    }

    private var formatAction: ((PreviewFormat) -> Void)? {
        kind.isJSON ? nil : { applyFormat($0) }
    }

    private func formatJSON() {
        switch JSONFormatter.pretty(document.text, kind: kind) {
        case .success(let text):
            let selection = NSRange(location: 0, length: 0)
            state.replacePreviewText(
                in: $document, with: text, selecting: selection, undoSelection: selection,
                undoManager: undoManager ?? NSApp.keyWindow?.undoManager, actionName: "格式化 JSON"
            )
        case .failure(let error):
            let position = JSONSourcePosition(offset: error.offset, in: document.text)
            let alert = NSAlert()
            alert.messageText = "JSON 有错误，未格式化"
            alert.informativeText = "第 \(position.line) 行，第 \(position.column) 列：\(error.message)"
            alert.addButton(withTitle: "定位到错误")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn {
                if mode == .read { mode = .split }
                state.selectionRequest = NSRange(location: min(error.offset, (document.text as NSString).length), length: 0)
            }
        }
    }

    private func applyFormat(_ action: PreviewFormat) {
        if let selection = state.previewSelection {
            guard let edit = PreviewTextEdit.make(action, in: document.text, selection: selection) else { return }
            state.replacePreviewText(
                in: $document, with: edit.text, selecting: edit.selection, undoSelection: selection.range,
                undoManager: undoManager ?? NSApp.keyWindow?.undoManager, actionName: action.title
            )
            return
        }
        switch action {
        case .unordered: queue(.prefixLines("- "))
        case .ordered: queue(.prefixLines("1. "))
        case .bold, .italic, .strike, .code:
            guard let delimiter = action.delimiter else { return }
            queue(.wrap(prefix: delimiter, suffix: delimiter, placeholder: action == .code ? "code" : "文字"))
        }
    }
    private func queue(_ kind: EditorCommandKind) {
        let range = state.previewSelection?.range ?? state.previewRestoration?.range
        if mode == .read {
            mode = .split
        }
        state.clearPreviewSelection()
        state.editCommand = EditorCommand(kind: kind, targetRange: range)
    }

    private func insertTable(_ size: MarkdownTableSize) {
        let current = state.previewSelection?.range ?? state.selectedRange
        let anchor = mode == .read && state.previewSelection == nil ? nil : current.location
        let insertion = MarkdownTableInsertion.make(size: size, in: document.text, after: anchor)
        state.replacePreviewText(
            in: $document, with: insertion.text, selecting: insertion.selection, undoSelection: current,
            undoManager: undoManager ?? NSApp.keyWindow?.undoManager, actionName: "插入表格"
        )
        if mode == .edit { state.selectionRequest = insertion.selection }
        else { state.headingJump = HeadingJump(line: insertion.line, isTable: true) }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择要插入 Markdown 的图片"
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        var path = selectedURL.path
        if let documentDirectory = fileURL?.deletingLastPathComponent(),
           path.hasPrefix(documentDirectory.path + "/") {
            path = String(path.dropFirst(documentDirectory.path.count + 1))
        } else {
            path = selectedURL.absoluteString
        }

        let title = selectedURL.deletingPathExtension().lastPathComponent
        queue(.insert("![\(title)](\(path))"))
    }

    private var workbenchColor: Color {
        Color(nsColor: Paper.color(paper.background))
    }

    private var sidebarColor: Color {
        paper.shade
    }

    private func exportHTML() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? "Inkfold 文档") + ".html"
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            try LocalImages.embed(in: html, directory: fileURL?.deletingLastPathComponent()).write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "HTML 导出失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func exportPDF() {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? "Inkfold 文档") + ".pdf"
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let markdown = document.text
        let baseURL = fileURL?.deletingLastPathComponent()
        state.isExportingPDF = true
        Task { @MainActor in
            defer { state.isExportingPDF = false }
            do {
                try await PDFExporter().export(markdown: markdown, baseURL: baseURL, font: previewFont, kind: kind, to: destination, in: window)
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "PDF 导出失败"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}
