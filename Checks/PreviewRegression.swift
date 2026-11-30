import AppKit
import SwiftUI
import WebKit

@main
struct PreviewRegression {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let assets = directory.appendingPathComponent("assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10"/></svg>"#
            .write(to: assets.appendingPathComponent("sample.svg"), atomically: true, encoding: .utf8)
        let document = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
        let resources = PreviewAssets()
        resources.directory = directory
        let web = PreviewWebView.createWebView(assets: resources)
        web.frame = CGRect(x: 0, y: 0, width: 360, height: 660)
        for font in [PreviewFont.system, .songti] {
            let html = MarkdownRenderer.page(text: document + "\n\n![](assets/sample.svg)\n\n![](assets/missing.svg)", theme: .init(isDark: false, contentWidth: .fluid, font: font), mapsSource: true)
            web.loadHTMLString(html, baseURL: directory)
            let deadline = Date().addingTimeInterval(12)
            while web.isLoading && Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
            let result = try await web.evaluateJavaScript("""
            (() => {
              const table = Array.from(document.querySelectorAll('.table-scroll')).find(t => t.scrollWidth > t.clientWidth);
              if (table) table.scrollLeft = table.scrollWidth;
              return {font:getComputedStyle(document.body).fontFamily,
                count:document.querySelectorAll('table').length,
                horizontal:!!table && table.scrollLeft > 0,
                pageFits:document.documentElement.scrollWidth <= innerWidth,
                image:document.querySelector('img[alt="assets/sample.svg"]')?.naturalWidth || 0,
                missing:Array.from(document.querySelectorAll('.missing-image')).some(e=>e.textContent.includes('assets/missing.svg'))};
            })()
            """) as? [String:Any] ?? [:]
            print(result)
            guard (result["font"] as? String)?.contains(font == .system ? "-apple-system" : "Songti SC") == true,
                  result["count"] as? Int == 11, result["horizontal"] as? Bool == true,
                  result["pageFits"] as? Bool == true, result["missing"] as? Bool == true,
                  result["image"] as? Int == 20 else { throw CocoaError(.fileReadCorruptFile) }
        }
        let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
        resources.directory = sourceURL.deletingLastPathComponent()
        let nav = PreviewWebView.Coordinator()
        web.navigationDelegate = nav
        guard let heading = OutlineParser.parse(document).first(where: { $0.title.contains("4.2 需求清单") }) else { throw CocoaError(.fileReadCorruptFile) }
        nav.pendingJump = HeadingJump(line: heading.id)
        nav.navigation = web.loadHTMLString(MarkdownRenderer.page(text: document, theme: .init(isDark: false, contentWidth: .wide)), baseURL: resources.directory)
        let end = Date().addingTimeInterval(10)
        while !nav.ready && Date() < end { try await Task.sleep(for: .milliseconds(50)) }
        let ok = try await web.evaluateJavaScript("""
          (() => {
            const target = document.getElementById('section-\(heading.id)');
            return scrollY > 0 && Math.abs(target.getBoundingClientRect().top) < 2
              && target.nextElementSibling.querySelectorAll('th').length === 4;
          })()
          """)
        guard ok as? Bool == true else { throw CocoaError(.fileReadCorruptFile) }
        let images = try await web.evaluateJavaScript("Array.from(document.images).filter(i=>i.naturalWidth>0).length")
        print("4.2 heading at viewport top, four table headers; local images loaded:", images as? Int ?? 0)
        if CommandLine.arguments.contains("--with-assets"), images as? Int != 4 { throw CocoaError(.fileReadCorruptFile) }
        if CommandLine.arguments.contains("--with-assets") {
            let portable = LocalImages.embed(in: MarkdownRenderer.page(text: document, theme: .init(isDark: false, contentWidth: .wide)), directory: resources.directory)
            let isolated = directory.appendingPathComponent("export.html")
            try portable.write(to: isolated, atomically: true, encoding: .utf8)
            web.loadFileURL(isolated, allowingReadAccessTo: isolated)
            let deadline = Date().addingTimeInterval(10)
            while web.isLoading && Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
            let decoded = try await web.evaluateJavaScript("Array.from(document.images).filter(i=>i.src.startsWith('data:image/') && i.naturalWidth>0).length")
            guard decoded as? Int == 4 else { throw CocoaError(.fileReadCorruptFile) }
            print("isolated HTML: all four embedded images decoded")
        }
        let mappingFixture = "😀\r\n\r\n 重复目标 & 正文\r\n\r\n 重复目标 & 正文"
        web.loadHTMLString(MarkdownRenderer.page(
            text: mappingFixture, theme: .init(isDark: false, contentWidth: .wide), mapsSource: true
        ), baseURL: nil)
        let mappingDeadline = Date().addingTimeInterval(10)
        while web.isLoading && Date() < mappingDeadline { try await Task.sleep(for: .milliseconds(50)) }
        let mapped = try await web.evaluateJavaScript("""
          Array.from(document.querySelectorAll('[data-source-start]'))
            .filter(span => span.textContent === '重复目标 & 正文')
            .map(span => Number(span.dataset.sourceStart))
          """) as? [Int]
        let original = mappingFixture as NSString
        let expected = [
            original.range(of: "重复目标 & 正文").location,
            original.range(of: "重复目标 & 正文", options: .backwards).location
        ]
        guard mapped == expected else { throw CocoaError(.fileReadCorruptFile) }
        print("WebKit source mapping: duplicate paragraphs at distinct UTF-16 offsets", expected)
        try await checkPreviewEditing()
        try await checkTableWidths()
        try checkDocumentTransaction()
        for n in [1, 10] {
            let sample = String(repeating: document + "\n", count: n)
            let start = ContinuousClock.now
            _ = MarkdownRenderer.blocks(from: sample)
            print("render \(n)x:", start.duration(to: .now))
        }
    }

    @MainActor private static func checkTableWidths() async throws {
        let table = "| 项目 | 状态 |\n| --- | --- |\n| 次序 | 进行中 |"
        let text = table + "\n\n" + table
        let theme = RenderTheme(isDark: false, contentWidth: .fluid)
        let bridge = PreviewWebView.Coordinator()
        let view = PreviewWebView.createWebView(assets: bridge.assets, selectionHandler: bridge)
        view.frame = CGRect(x: 0, y: 0, width: 720, height: 540)
        view.navigationDelegate = bridge
        let revision = UUID().uuidString
        var changes: [String: TableLayout] = [:]
        var receivedCount = 0
        bridge.selectionRevision = revision
        bridge.onTableLayout = { key, value in changes[key] = value; receivedCount += 1 }
        bridge.navigation = view.loadHTMLString(MarkdownRenderer.page(
            text: text, theme: theme, mapsSource: true, selectionRevision: revision
        ), baseURL: nil)
        try await waitUntil("table resizing preview ready") { bridge.ready }
        let snapshotScript = """
            Array.from(document.querySelectorAll('[data-table-key]')).map(wrapper => {
                const table = wrapper.querySelector('table');
                return [table.offsetWidth, table.tHead.rows[0].cells[0].offsetWidth];
            })
            """
        guard let before = try await view.evaluateJavaScript(snapshotScript) as? [[Int]],
              before.count == 2 else { throw failure("both original tables render") }
        func drag(_ handle: String, by distance: Int) async throws {
            _ = try await view.evaluateJavaScript("""
                (() => {
                    const grip = document.querySelector('#table-0 \(handle)');
                    const rect = grip.getBoundingClientRect();
                    const x = rect.left + rect.width / 2;
                    const init = { pointerId: 5, button: 0, bubbles: true, cancelable: true };
                    grip.dispatchEvent(new PointerEvent('pointerdown', {...init, clientX: x}));
                    window.dispatchEvent(new PointerEvent('pointermove', {...init, clientX: x + \(distance)}));
                    window.dispatchEvent(new PointerEvent('pointerup', {...init, clientX: x + \(distance)}));
                })()
                """)
        }
        try await drag(".inkfold-table-grip:not([data-edge])", by: 48)
        try await waitUntil("column drag committed to desktop") { receivedCount == 1 }
        guard let columns = try await view.evaluateJavaScript(snapshotScript) as? [[Int]],
              abs(columns[0][0] - before[0][0]) <= 2, columns[0][1] > before[0][1] + 35,
              columns[1] == before[1], changes.count == 1 else { throw failure("adjacent widths only") }
        try await drag(".inkfold-table-grip[data-edge]", by: 65)
        try await waitUntil("entire-table drag committed to desktop") { receivedCount == 2 }
        guard let resized = try await view.evaluateJavaScript(snapshotScript) as? [[Int]],
              resized[0][0] > columns[0][0] + 50, resized[1] == before[1] else { throw failure("outer edge resizes one table") }

        let exported = MarkdownRenderer.page(text: text, theme: theme, tableLayouts: changes)
        guard exported.components(separatedBy: "<colgroup>").count - 1 == 1,
              !exported.contains("inkfold-table-grip") else { throw failure("HTML preserves custom width only") }
        let suite = "InkfoldPreviewRegression." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { throw failure("table defaults test domain") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let documentURL = URL(fileURLWithPath: "/private/tmp/inkfold-preview-table-check.md")
        TableLayoutPreferences.save(changes, document: documentURL, defaults: defaults)
        bridge.tableLayouts = TableLayoutPreferences.load(document: documentURL, defaults: defaults)
        guard bridge.tableLayouts == changes, TableLayoutPreferences.load(
            document: documentURL.deletingLastPathComponent().appendingPathComponent("other.md"), defaults: defaults
        ).isEmpty else { throw failure("table widths stored separately per document") }
        bridge.ready = false
        bridge.navigation = view.loadHTMLString(MarkdownRenderer.page(
            text: text, theme: theme, mapsSource: true, selectionRevision: revision
        ), baseURL: nil)
        try await waitUntil("document reloaded with saved table layout") { bridge.ready }
        guard let restored = try await view.evaluateJavaScript(snapshotScript) as? [[Int]], restored == resized else {
            throw failure("table width restored on reopening preview")
        }
        _ = try await view.evaluateJavaScript("document.querySelector('.inkfold-table-tools button').click()")
        try await waitUntil("auto width reset committed") { receivedCount == 3 }
        guard changes.isEmpty, let reset = try await view.evaluateJavaScript(snapshotScript) as? [[Int]],
              reset == before else { throw failure("auto width restored for only the custom table") }
        view.pageZoom = 2
        try await drag(".inkfold-table-grip:not([data-edge])", by: 20)
        try await waitUntil("column drag at 200% zoom") { receivedCount == 4 }
        guard let zoomed = try await view.evaluateJavaScript(snapshotScript) as? [[Int]],
              zoomed[0][1] > 56 else { throw failure("minimum column width at 200% zoom") }
        let savedWidths = changes
        _ = try await view.evaluateJavaScript("""
            (() => {
                const grip = document.querySelector('#table-0 .inkfold-table-grip');
                const event = { pointerId: 8, button: 0, bubbles: true, cancelable: true, clientX: 100 };
                grip.dispatchEvent(new PointerEvent('pointerdown', event));
                window.dispatchEvent(new PointerEvent('pointermove', {...event, clientX: 150}));
                window.dispatchEvent(new PointerEvent('pointercancel', event));
            })()
            """)
        guard changes == savedWidths,
              let cancelled = try await view.evaluateJavaScript(snapshotScript) as? [[Int]], cancelled == zoomed else {
            throw failure("cancelled drag restores its starting width without committing")
        }
        print("WebKit tables: two independent drags, other table unchanged, per-document restore, reset and HTML export")
    }

    @MainActor private static func checkPreviewEditing() async throws {
        let bridge = PreviewWebView.Coordinator()
        let view = PreviewWebView.createWebView(assets: bridge.assets, selectionHandler: bridge)
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        view.navigationDelegate = bridge
        let paragraph = String(repeating: "随时查看任务进展和执行结果", count: 5)
        let text = paragraph + "\n\n" + paragraph
        let theme = RenderTheme(isDark: false, contentWidth: .fluid)
        let revision = UUID().uuidString
        var current: PreviewTextSelection?
        var edit: PreviewTextEdit?
        bridge.selectionRevision = revision
        bridge.onSelection = { current = $0 }
        bridge.onFormat = { action, selection in
            edit = PreviewTextEdit.make(action, in: text, selection: selection)
        }
        bridge.navigation = view.loadHTMLString(MarkdownRenderer.page(
            text: text, theme: theme, mapsSource: true, selectionRevision: revision
        ), baseURL: nil)
        try await waitUntil("initial selection-bridge navigation") { bridge.ready }
        let installed = try await view.evaluateJavaScript("!!document.getElementById('inkfold-selection-toolbar')")
        guard installed as? Bool == true else { throw failure("selection script installed in WebKit") }
        _ = try await view.evaluateJavaScript("""
          (() => {
            const second = document.querySelectorAll('[data-source-start]')[1];
            const firstCharacter = document.createRange();
            firstCharacter.setStart(second.firstChild, 0);
            firstCharacter.setEnd(second.firstChild, 1);
            const r = firstCharacter.getBoundingClientRect();
            second.dispatchEvent(new MouseEvent('dblclick', {bubbles:true,clientX:r.left+2,clientY:(r.top+r.bottom)/2}));
          })()
          """)
        let liveSelection = try await view.evaluateJavaScript("getSelection()?.toString() || ''") as? String ?? ""
        try await waitUntil("selection posted after simulated double-click: \(liveSelection)") { current != nil }
        guard let selection = current, selection.range.location == paragraph.utf16.count + 2,
              selection.range.length > 4, selection.range.length < paragraph.utf16.count else {
            throw failure("mapped double-click range: \(String(describing: current))")
        }
        let toolbarVisible = try await view.evaluateJavaScript("!document.getElementById('inkfold-selection-toolbar').hidden")
        guard toolbarVisible as? Bool == true else { throw failure("toolbar visible for the selection") }
        _ = try await view.evaluateJavaScript("document.querySelector('#inkfold-selection-toolbar [data-action=bold]').click()")
        try await waitUntil("bold command from floating toolbar") { edit != nil }
        guard let edit, edit.text.hasPrefix(paragraph + "\n\n**") else { throw failure("bold wraps only second paragraph") }
        bridge.ready = false
        current = nil
        let nextRevision = UUID().uuidString
        bridge.selectionRevision = nextRevision
        bridge.restoration = PreviewSelectionRestoration(text: edit.text, range: edit.selection)
        bridge.navigation = view.loadHTMLString(MarkdownRenderer.page(
            text: edit.text, theme: theme, mapsSource: true, selectionRevision: nextRevision
        ), baseURL: nil)
        try await waitUntil("bold selection restored after render") { current?.mark == .bold }
        guard current?.range == edit.selection else { throw failure("restored range matches edit") }
        print("WebKit editing: second duplicate, whole visual line, command bridge and restored bold selection")
    }

    private static func failure(_ description: String) -> NSError {
        NSError(domain: "InkfoldPreviewRegression", code: 1, userInfo: [NSLocalizedDescriptionKey: description])
    }

    @MainActor private static func checkDocumentTransaction() throws {
        let original = "第一段。\n\n第二段。"
        var document = InkfoldDocument(text: original)
        let binding = Binding(get: { document }, set: { document = $0 })
        let target = (original as NSString).range(of: "第二段")
        let selection = PreviewTextSelection(range: target, run: target, mark: nil, listEditable: true)
        guard let edit = PreviewTextEdit.make(.bold, in: document.text, selection: selection) else {
            throw failure("read-mode document edit")
        }
        let state = WorkspaceState()
        let manager = UndoManager()
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        state.replacePreviewText(in: binding, with: edit.text, selecting: edit.selection, undoSelection: target,
                                 undoManager: manager, actionName: "加粗")
        manager.endUndoGrouping()
        guard document.text == edit.text, state.previewRestoration?.range == edit.selection else {
            throw failure("read-mode document transaction and selected range")
        }
        manager.undo()
        guard document.text == original, state.previewRestoration?.range == target else {
            throw failure("single undo restores original document and selection")
        }
        manager.redo()
        guard document.text == edit.text, state.previewRestoration?.range == edit.selection else {
            throw failure("redo restores formatted text and selection")
        }
        let editor = MarkdownTextView(
            text: .constant(original), selectedRange: .constant(NSRange(location: 0, length: 0)),
            selectionRequest: .constant(nil), editCommand: .constant(nil),
            previewRange: target, onEditorSelection: {}, paper: .white, editorFont: .mono, zoom: 1
        )
        let coordinator = editor.makeCoordinator()
        let view = NSTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 500))
        view.string = original
        coordinator.textView = view
        coordinator.applyPreviewRange(target)
        guard view.selectedRange().length == 0,
              view.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: target.location,
                                                      effectiveRange: nil) is NSColor else {
            throw failure("native editor mirror adds color without replacing the editor selection")
        }
        coordinator.applyPreviewRange(nil)
        guard view.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: target.location,
                                                      effectiveRange: nil) == nil else {
            throw failure("native editor mirror clears its temporary highlight")
        }
        // Commands opened from the preview must use that range, even if the source caret is elsewhere.
        let targetEditor = MarkdownTextView(
            text: .constant(original), selectedRange: .constant(NSRange(location: 0, length: 0)),
            selectionRequest: .constant(nil), editCommand: .constant(nil),
            previewRange: nil, onEditorSelection: {}, paper: .white, editorFont: .mono, zoom: 1
        ).makeCoordinator()
        let commandView = NSTextView()
        commandView.string = original
        commandView.setSelectedRange(NSRange(location: 0, length: 0))
        targetEditor.textView = commandView
        targetEditor.apply(EditorCommand(kind: .wrap(prefix: "[", suffix: "](https://)", placeholder: "链接"), targetRange: target))
        guard commandView.string == "第一段。\n\n[第二段](https://)。" else {
            throw failure("preview fallback command uses the preview range rather than source caret")
        }
        commandView.string = "# 原标题\r\n正文\r\n"
        targetEditor.apply(EditorCommand(kind: .heading(2), targetRange: NSRange(location: 2, length: 3)))
        guard commandView.string == "## 原标题\r\n正文\r\n" else {
            throw failure("heading level changes replace the old marker and preserve line endings")
        }
        let tableLayout = TableLayout(width: 120, columns: [42, 58])
        manager.beginUndoGrouping()
        state.replaceTableLayout(tableLayout, for: "test-table", fileURL: nil, undoManager: manager)
        manager.endUndoGrouping()
        manager.undo()
        guard state.tableLayouts.isEmpty else { throw failure("table width change has one undo step") }
        manager.redo()
        guard state.tableLayouts["test-table"] == tableLayout else { throw failure("table width redo") }
        print("AppKit editing: document mutation, one-step undo, redo and passive source highlight")
    }

    @MainActor private static func waitUntil(_ description: String, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(8)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(30)) }
        guard condition() else { throw failure(description) }
    }
}
