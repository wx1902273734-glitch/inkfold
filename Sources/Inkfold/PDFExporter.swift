import AppKit
import PDFKit
import WebKit

@MainActor
final class PDFExporter: NSObject, WKNavigationDelegate {
    private enum ExportError: LocalizedError {
        case renderFailed

        var errorDescription: String? {
            "未能生成有效的 PDF。请重试，或先导出 HTML。"
        }
    }

    private let webView: WKWebView
    private var loadContinuation: CheckedContinuation<Void, any Error>?
    private var printContinuation: CheckedContinuation<Bool, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    func export(markdown: String, baseURL: URL?, font: PreviewFont = .serif, kind: DocumentKind = .markdown, to destination: URL, in window: NSWindow) async throws {
        let html = MarkdownRenderer.page(
            text: markdown,
            theme: RenderTheme(isDark: false, contentWidth: .fluid, font: font),
            forPDF: true,
            kind: kind
        )
        try await withCheckedThrowingContinuation { continuation in
            loadContinuation = continuation
            if webView.loadHTMLString(LocalImages.embed(in: html, directory: baseURL), baseURL: baseURL) == nil {
                finishLoading(.failure(ExportError.renderFailed))
            }
        }

        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let temporaryPDF = temporaryDirectory.appendingPathComponent("document.pdf")

        let settings = NSPrintInfo(dictionary: [:])
        settings.paperSize = NSSize(width: 595.28, height: 841.89)
        settings.leftMargin = 44
        settings.rightMargin = 44
        settings.topMargin = 46
        settings.bottomMargin = 46
        settings.isHorizontallyCentered = false
        settings.isVerticallyCentered = false
        settings.jobDisposition = .save
        settings.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = temporaryPDF

        let operation = webView.printOperation(with: settings)
        // WebKit needs the main run loop to compute page ranges for the print thread.
        operation.view?.frame = webView.bounds
        operation.canSpawnSeparateThread = true
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.jobTitle = destination.deletingPathExtension().lastPathComponent

        let printed = await withCheckedContinuation { continuation in
            printContinuation = continuation
            operation.runModal(
                for: window,
                delegate: self,
                didRun: #selector(didPrint(_:success:context:)),
                contextInfo: nil
            )
        }
        guard printed,
              let data = try? Data(contentsOf: temporaryPDF),
              let pdf = PDFDocument(data: data),
              pdf.pageCount > 0 else {
            throw ExportError.renderFailed
        }
        try data.write(to: destination, options: .atomic)
    }

    @objc nonisolated private func didPrint(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
        Task { @MainActor in
            let continuation = printContinuation
            printContinuation = nil
            continuation?.resume(returning: success)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finishLoading(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finishLoading(.failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finishLoading(.failure(ExportError.renderFailed))
    }

    private func finishLoading(_ result: Result<Void, any Error>) {
        let continuation = loadContinuation
        loadContinuation = nil
        continuation?.resume(with: result)
    }
}
