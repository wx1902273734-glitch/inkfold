import Foundation

enum PreviewFormat: String {
    case bold, italic, strike, code, unordered, ordered

    var delimiter: String? {
        switch self {
        case .bold: "**"
        case .italic: "*"
        case .strike: "~~"
        case .code: "`"
        case .unordered, .ordered: nil
        }
    }

    var title: String {
        switch self {
        case .bold: "加粗"
        case .italic: "斜体"
        case .strike: "删除线"
        case .code: "行内代码"
        case .unordered: "无序列表"
        case .ordered: "有序列表"
        }
    }
}

struct PreviewTextSelection: Equatable {
    let range: NSRange
    let run: NSRange?
    let mark: PreviewFormat?
    let listEditable: Bool
}

struct PreviewTextEdit {
    let text: String
    let selection: NSRange

    static func make(_ action: PreviewFormat, in text: String, selection: PreviewTextSelection) -> Self? {
        let source = text as NSString
        let range = selection.range
        guard range.length > 0, range.location >= 0, range.location <= source.length,
              range.length <= source.length - range.location, Range(range, in: text) != nil else { return nil }

        if let delimiter = action.delimiter {
            guard let run = selection.run, NSIntersectionRange(run, range) == range else { return nil }
            let selected = source.substring(with: range)
            let markerLength = delimiter.utf16.count
            if selection.mark == action, run == range {
                guard range.location >= markerLength, source.length - NSMaxRange(range) >= markerLength else { return nil }
                let editRange = NSRange(location: range.location - markerLength, length: range.length + 2 * markerLength)
                guard source.substring(with: editRange) == delimiter + selected + delimiter else { return nil }
                return .init(text: source.replacingCharacters(in: editRange, with: selected),
                             selection: NSRange(location: editRange.location, length: range.length))
            }
            guard selection.mark == nil, !selected.contains(where: \.isNewline),
                  let character = delimiter.first, !selected.contains(character) else { return nil }
            let trimmed = selected.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let relative = (selected as NSString).range(of: trimmed, options: .literal)
            let target = NSRange(location: range.location + relative.location, length: relative.length)
            let replacement = delimiter + trimmed + delimiter
            return .init(text: source.replacingCharacters(in: target, with: replacement),
                         selection: NSRange(location: target.location + markerLength, length: target.length))
        }

        guard selection.listEditable else { return nil }
        var lineStart = 0
        var contentEnd = 0
        source.getLineStart(&lineStart, end: nil, contentsEnd: &contentEnd, for: NSRange(location: range.location, length: 0))
        guard NSMaxRange(range) <= contentEnd else { return nil }
        let line = source.substring(with: NSRange(location: lineStart, length: contentEnd - lineStart)) as NSString
        let indentation = line.range(of: #"^[\t ]*"#, options: .regularExpression).length
        let body = line.substring(from: indentation) as NSString
        let oldPrefix = body.range(of: #"^(?:[-+*][\t ]+|\d+[.)][\t ]+)"#, options: .regularExpression)
        let oldLength = oldPrefix.location == NSNotFound ? 0 : oldPrefix.length
        let oldOrdered = oldLength > 0 && body.substring(to: oldLength).first?.isNumber == true
        let newOrdered = action == .ordered
        let prefix = oldLength > 0 && oldOrdered == newOrdered ? "" : newOrdered ? "1. " : "- "
        let target = NSRange(location: lineStart + indentation, length: oldLength)
        guard NSMaxRange(target) <= range.location else { return nil }
        return .init(text: source.replacingCharacters(in: target, with: prefix),
                     selection: NSRange(location: range.location + prefix.utf16.count - oldLength, length: range.length))
    }
}

struct MarkdownTableSize: Equatable {
    let columns: Int
    let rows: Int

    var title: String { "\(columns) 列 × \(rows) 行（含表头）" }
}

struct MarkdownTableInsertion {
    let text: String
    let line: Int
    let selection: NSRange

    static func make(size: MarkdownTableSize, in text: String, after anchor: Int?) -> Self {
        let source = text as NSString
        var location = source.length
        var start = 0
        var fence: (marker: String, start: Int)?
        while start < source.length {
            var end = 0, contentEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: start, length: 0))
            let line = source.substring(with: NSRange(location: start, length: contentEnd - start))
                .trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if MarkdownRenderer.closesFence(line, open.marker) { fence = nil }
            } else if let open = MarkdownRenderer.openFence(line) {
                fence = (open, start)
            } else if let anchor, start >= anchor, line.isEmpty {
                location = start
                break
            }
            start = end
        }
        if let fence { location = fence.start }
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        let before = source.substring(to: location)
        let after = source.substring(from: location)
        let separator = before.isEmpty || before.hasSuffix(newline + newline)
            ? "" : before.hasSuffix(newline) ? newline : newline + newline
        let header = "| " + (1...size.columns).map { "列 \($0)" }.joined(separator: " | ") + " |"
        let rule = "|" + String(repeating: " --- |", count: size.columns)
        let row = "|" + String(repeating: "   |", count: size.columns)
        let table = ([header, rule] + Array(repeating: row, count: size.rows - 1)).joined(separator: newline)
        let prefix = before + separator
        let line = prefix.components(separatedBy: newline).count - 1
        let tailSeparator = after.isEmpty || after.first?.isNewline == true ? "" : newline
        let result = prefix + table + newline + tailSeparator + after
        return .init(text: result, line: line, selection: NSRange(location: prefix.utf16.count, length: 0))
    }
}
