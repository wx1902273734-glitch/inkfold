import AppKit
import SwiftUI

enum EditorCommandKind: Equatable {
    case insert(String)
    case wrap(prefix: String, suffix: String, placeholder: String)
    case prefixLines(String)
    case heading(Int)
}

struct EditorCommand: Identifiable, Equatable {
    let id = UUID()
    let kind: EditorCommandKind
    var targetRange: NSRange?
}

struct MarkdownTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var selectedRange: NSRange
    @Binding var selectionRequest: NSRange?
    @Binding var editCommand: EditorCommand?
    let previewRange: NSRange?
    let onEditorSelection: () -> Void
    let paper: Paper
    let editorFont: EditorFont
    let zoom: Double
    var kind: DocumentKind = .markdown

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = !kind.isJSON
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.textContainerInset = NSSize(width: 28, height: 34)
        textView.drawsBackground = false
        textView.font = editorFont.font(size: 15 * DocumentZoom.clamp(zoom))
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.applyHighlighting(paper: paper)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.parent = self

        if textView.string != text {
            context.coordinator.applyPreviewRange(nil)
            let previousSelection = textView.selectedRange()
            textView.string = text
            textView.setSelectedRange(NSRange(location: min(previousSelection.location, (text as NSString).length), length: 0))
            context.coordinator.applyHighlighting(paper: paper)
        } else if context.coordinator.lastPaper != paper
                    || context.coordinator.lastFont != editorFont
                    || context.coordinator.lastZoom != DocumentZoom.clamp(zoom) {
            context.coordinator.applyHighlighting(paper: paper)
        }

        if let request = selectionRequest {
            let safeLocation = min(request.location, (textView.string as NSString).length)
            let safeLength = min(request.length, (textView.string as NSString).length - safeLocation)
            let safeRange = NSRange(location: safeLocation, length: safeLength)
            textView.setSelectedRange(safeRange)
            textView.scrollRangeToVisible(safeRange)
            textView.window?.makeFirstResponder(textView)
            DispatchQueue.main.async {
                selectionRequest = nil
            }
        }

        if let command = editCommand, context.coordinator.lastCommandID != command.id {
            context.coordinator.lastCommandID = command.id
            context.coordinator.apply(command)
            DispatchQueue.main.async {
                editCommand = nil
            }
        }
        context.coordinator.applyPreviewRange(previewRange)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextView
        weak var textView: NSTextView?
        var isApplyingHighlight = false
        var lastPaper: Paper?
        var lastFont: EditorFont?
        var lastZoom: Double?
        var lastCommandID: UUID?
        private var displayedPreviewRange: NSRange?

        init(parent: MarkdownTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingHighlight, let textView else { return }
            parent.text = textView.string
            applyHighlighting(paper: parent.paper)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView else { return }
            parent.selectedRange = textView.selectedRange()
            if !isApplyingHighlight, textView.window?.firstResponder === textView {
                DispatchQueue.main.async { [weak self] in self?.parent.onEditorSelection() }
            }
        }

        func applyPreviewRange(_ range: NSRange?) {
            guard displayedPreviewRange != range, let textView, let layout = textView.layoutManager else { return }
            let length = (textView.string as NSString).length
            if let old = displayedPreviewRange, old.location < length {
                layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange:
                    NSRange(location: old.location, length: min(old.length, length - old.location)))
            }
            displayedPreviewRange = nil
            guard let range, range.location < length, range.length <= length - range.location else { return }
            let color = Paper.color(parent.paper.selection)
            layout.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
            textView.scrollRangeToVisible(range)
            displayedPreviewRange = range
        }

        func apply(_ command: EditorCommand) {
            guard let textView else { return }
            let source = textView.string as NSString
            let selection = command.targetRange ?? textView.selectedRange()
            let safeLocation = min(selection.location, source.length)
            let safeLength = min(selection.length, source.length - safeLocation)
            let safeRange = NSRange(location: safeLocation, length: safeLength)
            let selectedText = source.substring(with: safeRange)

            let replacement: String
            let resultingSelection: NSRange

            switch command.kind {
            case let .heading(level):
                let lineRange = source.lineRange(for: safeRange)
                let original = source.substring(with: lineRange)
                let heading = level < 1 ? "" : String(repeating: "#", count: min(6, level)) + " "
                var transformed = ""
                original.enumerateSubstrings(in: original.startIndex..<original.endIndex, options: [.byLines, .substringNotRequired]) {
                    _, contentRange, enclosingRange, _ in
                    let content = String(original[contentRange])
                    let ending = String(original[contentRange.upperBound..<enclosingRange.upperBound])
                    if content.trimmingCharacters(in: .whitespaces).isEmpty {
                        transformed += content + ending
                    } else {
                        let stripped = content.replacingOccurrences(of: #"^[\t ]*#{1,6}[\t ]+"#,
                                                                    with: "", options: .regularExpression)
                        transformed += heading + stripped + ending
                    }
                }
                if transformed.isEmpty { transformed = heading }
                textView.insertText(transformed, replacementRange: lineRange)
                finishCommand(in: textView, selection: NSRange(location: lineRange.location,
                                                              length: transformed.utf16.count))
                return
            case let .insert(content):
                replacement = content
                resultingSelection = NSRange(location: safeRange.location + (content as NSString).length, length: 0)

            case let .wrap(prefix, suffix, placeholder):
                let body = selectedText.isEmpty ? placeholder : selectedText
                replacement = prefix + body + suffix
                resultingSelection = NSRange(
                    location: safeRange.location + (prefix as NSString).length,
                    length: (body as NSString).length
                )

            case let .prefixLines(prefix):
                let lineRange = source.lineRange(for: safeRange)
                let block = source.substring(with: lineRange)
                let lines = block.components(separatedBy: "\n")
                replacement = lines.enumerated().map { index, line in
                    if line.isEmpty && index == lines.count - 1 { return line }
                    return prefix + line
                }.joined(separator: "\n")
                textView.insertText(replacement, replacementRange: lineRange)
                resultingSelection = NSRange(location: lineRange.location, length: (replacement as NSString).length)
                finishCommand(in: textView, selection: resultingSelection)
                return
            }

            textView.insertText(replacement, replacementRange: safeRange)
            finishCommand(in: textView, selection: resultingSelection)
        }

        private func finishCommand(in textView: NSTextView, selection: NSRange) {
            parent.text = textView.string
            textView.setSelectedRange(selection)
            textView.scrollRangeToVisible(selection)
            textView.window?.makeFirstResponder(textView)
            applyHighlighting(paper: parent.paper)
            parent.selectedRange = selection
        }

        func applyHighlighting(paper: Paper) {
            guard let textView, let storage = textView.textStorage else { return }
            let fullRange = NSRange(location: 0, length: storage.length)
            let selection = textView.selectedRange()
            let baseColor = Paper.color(paper.foreground)
            let mutedColor = Paper.color(paper.secondary)
            let accentColor = Paper.color(paper.accent)
            let codeColor = Paper.color(paper.codeInk)
            textView.selectedTextAttributes = [.backgroundColor: Paper.color(paper.selection)]
            textView.insertionPointColor = baseColor
            let fontSize = 15 * DocumentZoom.clamp(parent.zoom)

            isApplyingHighlight = true
            storage.beginEditing()
            storage.setAttributes([
                .font: parent.editorFont.font(size: fontSize),
                .foregroundColor: baseColor
            ], range: fullRange)

            if parent.kind.isJSON {
                apply(#"(?<![\w."])(?:-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null)(?![\w"])"#, color: mutedColor, storage: storage)
                apply(#""(?:[^"\\\n]|\\.)*""#, color: codeColor, storage: storage)
                apply(#""(?:[^"\\\n]|\\.)*"(?=\s*:)"#, color: accentColor, storage: storage)
                storage.endEditing()
                textView.setSelectedRange(selection)
                isApplyingHighlight = false
                lastPaper = paper
                lastFont = parent.editorFont
                lastZoom = DocumentZoom.clamp(parent.zoom)
                return
            }
            apply(#"(?m)^#{1,6}(?=\s).*$"#, color: accentColor, font: parent.editorFont.font(size: fontSize, bold: true), storage: storage)
            apply(#"(?m)^\s*(?:[-+*>]|\d+[.)])\s+"#, color: accentColor, storage: storage)
            apply(#"(?s)```.*?```|~~~.*?~~~"#, color: codeColor, storage: storage)
            apply(#"`[^`\n]+`"#, color: codeColor, storage: storage)
            apply(#"!?\[[^\]]*\]\([^\n)]+\)"#, color: accentColor, storage: storage)
            apply(#"(?m)^\s*\|.*\|\s*$"#, color: mutedColor, storage: storage)
            apply(#"(?m)^\s*(?:---+|___+|\*\*\*+)\s*$"#, color: mutedColor, storage: storage)

            storage.endEditing()
            textView.setSelectedRange(selection)
            isApplyingHighlight = false
            lastPaper = paper
            lastFont = parent.editorFont
            lastZoom = DocumentZoom.clamp(parent.zoom)
        }

        private func apply(_ pattern: String, color: NSColor, font: NSFont? = nil, storage: NSTextStorage) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            let range = NSRange(location: 0, length: storage.length)
            for match in regex.matches(in: storage.string, range: range) {
                storage.addAttribute(.foregroundColor, value: color, range: match.range)
                if let font {
                    storage.addAttribute(.font, value: font, range: match.range)
                }
            }
        }
    }
}
