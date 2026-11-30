import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct LivePreview: View {
    struct Input: Equatable, Sendable {
        let text: String
        let theme: RenderTheme
        var kind: DocumentKind = .markdown
        var expandAll = false

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.theme == rhs.theme && lhs.kind == rhs.kind && lhs.expandAll == rhs.expandAll
                && lhs.text.utf8.elementsEqual(rhs.text.utf8)
        }

        nonisolated func render(revision: String) async -> String {
            MarkdownRenderer.page(text: text, theme: theme, mapsSource: true, selectionRevision: revision,
                                  kind: kind, expandAll: expandAll)
        }
    }
    let input: Input
    let directory: URL?
    let jump: HeadingJump?
    let zoom: Double
    let restoration: PreviewSelectionRestoration?
    let onSelection: (PreviewTextSelection?) -> Void
    let onFormat: (PreviewFormat, PreviewTextSelection) -> Void
    let tableLayouts: [String: TableLayout]
    let onTableLayout: (String, TableLayout?) -> Void
    final class Rendered: ObservableObject {
        @Published var html = ""
        var input: Input?
        var revision: String?
    }
    @StateObject private var page = Rendered()

    var body: some View {
        PreviewWebView(
            html: page.html, baseURL: directory, jump: page.input == input ? jump : nil, zoom: zoom,
            selectionRevision: page.revision,
            restoration: page.input == input && restoration?.text == input.text ? restoration : nil,
            onSelection: { selection in
                if page.input == input { onSelection(selection) }
            },
            onFormat: { action, selection in
                if page.input == input { onFormat(action, selection) }
            },
            tableLayouts: tableLayouts,
            onTableLayout: onTableLayout
        )
            .task(id: input) {
                if !page.html.isEmpty {
                    do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
                }
                let revision = UUID().uuidString
                let result = await input.render(revision: revision)
                if !Task.isCancelled {
                    page.input = input
                    page.revision = revision
                    page.html = result
                }
            }
    }
}

final class PreviewAssets: NSObject, WKURLSchemeHandler {
    var directory: URL?

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let directory, let url = task.request.url, url.host == "document" else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        guard let (data, mime) = LocalImages.read(path: url.path, directory: directory) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct HeadingJump: Equatable {
    let line: Int
    var isTable = false
    let token = UUID()
}

struct PreviewSelectionRestoration: Equatable {
    let text: String
    let range: NSRange
    let id = UUID()
}

struct PreviewWebView: NSViewRepresentable {
    let html: String
    let baseURL: URL?
    let jump: HeadingJump?
    let zoom: Double
    var selectionRevision: String?
    var restoration: PreviewSelectionRestoration?
    var onSelection: ((PreviewTextSelection?) -> Void)?
    var onFormat: ((PreviewFormat, PreviewTextSelection) -> Void)?
    var tableLayouts: [String: TableLayout] = [:]
    var onTableLayout: ((String, TableLayout?) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        configureSelection(coordinator)
        let webView = Self.createWebView(assets: coordinator.assets, selectionHandler: coordinator)
        webView.pageZoom = DocumentZoom.clamp(zoom)
        context.coordinator.assets.directory = baseURL
        webView.navigationDelegate = context.coordinator
        context.coordinator.navigation = webView.loadHTMLString(html, baseURL: baseURL)
        context.coordinator.lastJump = jump
        context.coordinator.pendingJump = jump
        context.coordinator.lastHTML = html
        context.coordinator.lastBaseURL = baseURL
        context.coordinator.lastZoom = DocumentZoom.clamp(zoom)
        return webView
    }

    static func createWebView(assets: PreviewAssets, selectionHandler: (any WKScriptMessageHandler)? = nil) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(assets, forURLScheme: "inkfold-asset")
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let missingImages = """
        function showFailure(image) {
            if (!(image instanceof HTMLImageElement) || !image.isConnected) return;
            const notice = document.createElement('span');
            notice.className = 'missing-image';
            notice.textContent = '图片未能加载 · ' + (image.alt || image.getAttribute('src'));
            image.replaceWith(notice);
        }
        for (const image of Array.from(document.images)) {
            const src = image.getAttribute('src') || '';
            if (src && !/^(?:[a-z][a-z0-9+.-]*:|\\/|#)/i.test(src) && document.baseURI.startsWith('file:')) {
                image.alt ||= src;
                image.src = new URL(src, 'inkfold-asset://document/').href;
            }
            image.addEventListener('error', () => {
                if (image.complete && !image.naturalWidth) showFailure(image);
            });
            if (image.complete && !image.naturalWidth) showFailure(image);
        }
        """
        configuration.userContentController.addUserScript(WKUserScript(
            source: missingImages, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
        ))
        if let selectionHandler {
            configuration.userContentController.add(
                selectionHandler, contentWorld: .defaultClient, name: PreviewSelectionScript.name
            )
            configuration.userContentController.addUserScript(WKUserScript(
                source: PreviewSelectionScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
            ))
            configuration.userContentController.addUserScript(WKUserScript(
                source: PreviewTableScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient
            ))
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = true
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        configureSelection(coordinator)
        let normalizedZoom = DocumentZoom.clamp(zoom)
        if coordinator.lastZoom != normalizedZoom {
            webView.pageZoom = normalizedZoom
            coordinator.lastZoom = normalizedZoom
        }
        if let jump, coordinator.lastJump != jump {
            coordinator.lastJump = jump
            coordinator.pendingJump = jump
        }
        guard context.coordinator.lastHTML != html || context.coordinator.lastBaseURL != baseURL else {
            if coordinator.ready { coordinator.applyPosition(webView) }
            return
        }
        coordinator.ready = false
        coordinator.navigation = nil
        let script = "window.scrollY"
        webView.evaluateJavaScript(script) { result, _ in
            let scrollY = result as? Double ?? 0
            guard context.coordinator.lastHTML == html, context.coordinator.lastBaseURL == baseURL else { return }
            context.coordinator.assets.directory = baseURL
            coordinator.navigation = webView.loadHTMLString(html, baseURL: baseURL)
            context.coordinator.pendingScrollY = scrollY
        }
        context.coordinator.lastHTML = html
        context.coordinator.lastBaseURL = baseURL
    }

    private func configureSelection(_ coordinator: Coordinator) {
        coordinator.selectionRevision = selectionRevision
        coordinator.restoration = restoration
        coordinator.onSelection = onSelection
        coordinator.onFormat = onFormat
        coordinator.tableLayouts = tableLayouts
        coordinator.onTableLayout = onTableLayout
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: PreviewSelectionScript.name, contentWorld: .defaultClient
        )
        coordinator.onSelection = nil
        coordinator.onFormat = nil
        coordinator.onTableLayout = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let assets = PreviewAssets()
        var lastHTML = ""
        var lastBaseURL: URL?
        var lastZoom: Double?
        var pendingScrollY: Double?
        var navigation: WKNavigation?
        var ready = false
        var lastJump: HeadingJump?
        var pendingJump: HeadingJump?
        var selectionRevision: String?
        var restoration: PreviewSelectionRestoration?
        var lastRestoration: UUID?
        var onSelection: ((PreviewTextSelection?) -> Void)?
        var onFormat: ((PreviewFormat, PreviewTextSelection) -> Void)?
        var tableLayouts: [String: TableLayout] = [:]
        private var appliedTableLayouts: [String: TableLayout]?
        var onTableLayout: ((String, TableLayout?) -> Void)?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard ready, message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
                  let revision = body["revision"] as? String, revision == selectionRevision else { return }
            if let tableKey = body["tableKey"] as? String, tableKey.range(of: #"^[a-f0-9]{64}-[0-9]+$"#, options: .regularExpression) != nil {
                if let raw = body["layout"] as? [String: Any], let width = raw["width"] as? Double,
                   let columns = raw["columns"] as? [Double], let layout = TableLayout(width: width, columns: columns) {
                    onTableLayout?(tableKey, layout)
                } else if body["layout"] is NSNull {
                    onTableLayout?(tableKey, nil)
                }
                return
            }
            guard let selection = body["selection"] as? [String: Any],
                  let start = selection["start"] as? Int, let end = selection["end"] as? Int,
                  start >= 0, end > start else {
                onSelection?(nil)
                return
            }
            let runStart = selection["runStart"] as? Int ?? -1
            let runLength = selection["runLength"] as? Int ?? 0
            let run = runStart >= 0 && runLength > 0 && runLength <= Int.max - runStart
                ? NSRange(location: runStart, length: runLength) : nil
            let value = PreviewTextSelection(
                range: NSRange(location: start, length: end - start), run: run,
                mark: (selection["mark"] as? String).flatMap(PreviewFormat.init(rawValue:)),
                listEditable: selection["listEditable"] as? Bool == true
            )
            if let action = (body["action"] as? String).flatMap(PreviewFormat.init(rawValue:)) {
                onFormat?(action, value)
            } else {
                onSelection?(value)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            guard let navigation, navigation === self.navigation else { return }
            ready = true
            appliedTableLayouts = nil
            applyPosition(webView)
        }

        func applyPosition(_ webView: WKWebView) {
            if appliedTableLayouts != tableLayouts,
               let data = try? JSONEncoder().encode(tableLayouts), let json = String(data: data, encoding: .utf8) {
                appliedTableLayouts = tableLayouts
                webView.evaluateJavaScript("window.inkfoldSetTableLayouts?.(\(json))",
                                          in: nil, in: .defaultClient, completionHandler: nil)
            }
            if let jump = pendingJump {
                let prefix = jump.isTable ? "table" : "section"
                // JSON anchors can sit inside collapsed nodes; open the ancestors and flash the target.
                webView.evaluateJavaScript("""
                (() => { const target = document.getElementById('\(prefix)-\(jump.line)'); if (!target) return;
                  for (let node = target.parentElement; node; node = node.parentElement) if (node.tagName === 'DETAILS') node.open = true;
                  target.scrollIntoView({block:'start'}); target.classList.remove('inkfold-flash');
                  void target.offsetWidth; target.classList.add('inkfold-flash'); })()
                """)
                pendingJump = nil
                pendingScrollY = nil
            } else if let pendingScrollY {
                webView.evaluateJavaScript("window.scrollTo(0, \(pendingScrollY))")
                self.pendingScrollY = nil
            }
            if let restoration, lastRestoration != restoration.id {
                lastRestoration = restoration.id
                webView.evaluateJavaScript(
                    "window.inkfoldRestoreSelection?.(\(restoration.range.location), \(NSMaxRange(restoration.range)))",
                    in: nil, in: .defaultClient, completionHandler: nil
                )
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }
    }
}
