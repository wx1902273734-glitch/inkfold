import Foundation

struct OutlineHeading: Identifiable, Equatable {
    let id: Int
    let level: Int
    let title: String
    let range: NSRange
}

struct DocumentStatistics: Equatable {
    let words: Int
    let characters: Int
    let lines: Int
    let readingMinutes: Int

    static func analyze(_ text: String) -> DocumentStatistics {
        let nonWhitespace = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
        let latinWords = text.split { $0.isWhitespace || $0.isPunctuation }.filter { token in
            token.unicodeScalars.contains { $0.isASCII && CharacterSet.letters.contains($0) }
        }.count
        let cjkCharacters = text.unicodeScalars.filter { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }.count
        let words = latinWords + cjkCharacters
        let lines = max(1, text.components(separatedBy: .newlines).count)
        let minutes = words == 0 ? 0 : max(1, Int(ceil(Double(words) / 260.0)))

        return DocumentStatistics(
            words: words,
            characters: nonWhitespace,
            lines: lines,
            readingMinutes: minutes
        )
    }
}

enum OutlineParser {
    static func parse(_ text: String) -> [OutlineHeading] {
        let nsText = text as NSString
        var headings: [OutlineHeading] = []
        var line = 0
        var start = 0
        var fence: String?
        while start < nsText.length {
            var end = 0, contentEnd = 0
            nsText.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: start, length: 0))
            let range = NSRange(location: start, length: contentEnd - start)
            let value = nsText.substring(with: range).trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if MarkdownRenderer.closesFence(value, open) { fence = nil }
            } else if let open = MarkdownRenderer.openFence(value) {
                fence = open
            } else if let heading = MarkdownRenderer.heading(from: value) {
                headings.append(.init(id: line, level: heading.level, title: heading.title, range: range))
            }
            start = end
            line += 1
        }
        return headings
    }
}
