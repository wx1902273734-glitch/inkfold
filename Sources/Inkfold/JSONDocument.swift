import Foundation

enum DocumentKind: Sendable, Equatable {
    case markdown
    case json
    case jsonLines

    init(url: URL?) {
        switch url?.pathExtension.lowercased() {
        case "json", "geojson": self = .json
        case "jsonl", "ndjson": self = .jsonLines
        default: self = .markdown
        }
    }

    var isJSON: Bool { self != .markdown }
}

/// JSON value that keeps member order, raw number text and UTF-16 source offsets.
struct JSONNode: Sendable {
    indirect enum Value: Sendable {
        case object([JSONMember])
        case array([JSONNode])
        case string(String)
        case number(String)
        case bool(Bool)
        case null
    }

    let start: Int
    let value: Value
}

struct JSONMember: Sendable {
    let key: String
    let keyRange: NSRange
    let value: JSONNode
}

struct JSONParseError: Error, Equatable {
    let offset: Int
    let message: String
}

struct JSONParser {
    private let units: [UInt16]
    private var index: Int
    private let end: Int
    private var depth = 0

    static func parse(_ text: String) -> Result<JSONNode, JSONParseError> {
        let units = Array(text.utf16)
        return parse(units, from: 0, to: units.count)
    }

    static func parse(_ units: [UInt16], from start: Int, to end: Int) -> Result<JSONNode, JSONParseError> {
        var parser = JSONParser(units: units, index: start, end: end)
        do {
            parser.skipWhitespace()
            if units.count > start, units[start] == 0xFEFF { parser.index += 1; parser.skipWhitespace() }
            let node = try parser.parseValue()
            parser.skipWhitespace()
            guard parser.index == end else { throw parser.failure("根值之后还有多余内容") }
            return .success(node)
        } catch let error as JSONParseError {
            return .failure(error)
        } catch {
            return .failure(JSONParseError(offset: start, message: "无法解析"))
        }
    }

    private mutating func parseValue() throws -> JSONNode {
        guard index < end else { throw failure("内容意外结束") }
        let start = index
        switch units[index] {
        case 0x7B: return JSONNode(start: start, value: try parseObject())
        case 0x5B: return JSONNode(start: start, value: try parseArray())
        case 0x22: return JSONNode(start: start, value: .string(try parseString()))
        case 0x74: try expect("true"); return JSONNode(start: start, value: .bool(true))
        case 0x66: try expect("false"); return JSONNode(start: start, value: .bool(false))
        case 0x6E: try expect("null"); return JSONNode(start: start, value: .null)
        case 0x2D, 0x30...0x39: return JSONNode(start: start, value: .number(try parseNumber()))
        default: throw failure("这里需要一个值")
        }
    }

    private mutating func parseObject() throws -> JSONNode.Value {
        try enter()
        defer { depth -= 1 }
        index += 1
        var members: [JSONMember] = []
        skipWhitespace()
        if index < end, units[index] == 0x7D { index += 1; return .object(members) }
        while true {
            skipWhitespace()
            guard index < end, units[index] == 0x22 else { throw failure("这里需要用双引号包住的键名") }
            let keyStart = index
            let key = try parseString()
            let keyRange = NSRange(location: keyStart, length: index - keyStart)
            skipWhitespace()
            guard index < end, units[index] == 0x3A else { throw failure("键名后缺少冒号") }
            index += 1
            skipWhitespace()
            members.append(JSONMember(key: key, keyRange: keyRange, value: try parseValue()))
            skipWhitespace()
            guard index < end else { throw failure("对象没有闭合，缺少 }") }
            if units[index] == 0x2C { index += 1; continue }
            if units[index] == 0x7D { index += 1; return .object(members) }
            throw failure("字段之间缺少逗号，或对象缺少 }")
        }
    }

    private mutating func parseArray() throws -> JSONNode.Value {
        try enter()
        defer { depth -= 1 }
        index += 1
        var items: [JSONNode] = []
        skipWhitespace()
        if index < end, units[index] == 0x5D { index += 1; return .array(items) }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            guard index < end else { throw failure("数组没有闭合，缺少 ]") }
            if units[index] == 0x2C { index += 1; continue }
            if units[index] == 0x5D { index += 1; return .array(items) }
            throw failure("元素之间缺少逗号，或数组缺少 ]")
        }
    }

    private mutating func parseString() throws -> String {
        let opening = index
        index += 1
        var output: [UInt16] = []
        while index < end {
            let unit = units[index]
            switch unit {
            case 0x22:
                index += 1
                return String(decoding: output, as: UTF16.self)
            case 0x5C:
                index += 1
                guard index < end else { break }
                switch units[index] {
                case 0x22, 0x5C, 0x2F: output.append(units[index])
                case 0x62: output.append(0x08)
                case 0x66: output.append(0x0C)
                case 0x6E: output.append(0x0A)
                case 0x72: output.append(0x0D)
                case 0x74: output.append(0x09)
                case 0x75:
                    guard index + 4 < end, let scalar = UInt16(String(decoding: units[(index + 1)...(index + 4)], as: UTF16.self), radix: 16) else {
                        throw failure("\\u 后需要 4 位十六进制数")
                    }
                    output.append(scalar)
                    index += 4
                default: throw failure("无效的转义字符")
                }
                index += 1
            case 0x0A, 0x0D:
                throw failure("字符串里不能直接换行，需写成 \\n")
            default:
                output.append(unit)
                index += 1
            }
        }
        throw JSONParseError(offset: opening, message: "字符串没有闭合，缺少 \"")
    }

    private mutating func parseNumber() throws -> String {
        let start = index
        if units[index] == 0x2D { index += 1 }
        guard index < end, isDigit(units[index]) else { throw failure("数字格式不正确") }
        if units[index] == 0x30 { index += 1 } else { while index < end, isDigit(units[index]) { index += 1 } }
        if index < end, units[index] == 0x2E {
            index += 1
            guard index < end, isDigit(units[index]) else { throw failure("小数点后需要数字") }
            while index < end, isDigit(units[index]) { index += 1 }
        }
        if index < end, units[index] == 0x65 || units[index] == 0x45 {
            index += 1
            if index < end, units[index] == 0x2B || units[index] == 0x2D { index += 1 }
            guard index < end, isDigit(units[index]) else { throw failure("指数部分需要数字") }
            while index < end, isDigit(units[index]) { index += 1 }
        }
        return String(decoding: units[start..<index], as: UTF16.self)
    }

    private mutating func expect(_ word: String) throws {
        for unit in word.utf16 {
            guard index < end, units[index] == unit else { throw failure("这里需要一个值") }
            index += 1
        }
    }

    private mutating func enter() throws {
        depth += 1
        if depth > 512 { throw failure("嵌套层级超过 512") }
    }

    private mutating func skipWhitespace() {
        while index < end, [0x20, 0x09, 0x0A, 0x0D].contains(units[index]) { index += 1 }
    }

    private func isDigit(_ unit: UInt16) -> Bool { (0x30...0x39).contains(unit) }

    private func failure(_ message: String) -> JSONParseError {
        JSONParseError(offset: index, message: message)
    }
}

/// One record per non-empty line of a JSON Lines document.
struct JSONLineRecord: Sendable {
    let number: Int
    let line: Int
    let start: Int
    let result: Result<JSONNode, JSONParseError>
}

enum JSONLines {
    static func records(in text: String) -> [JSONLineRecord] {
        let units = Array(text.utf16)
        var records: [JSONLineRecord] = []
        var start = 0
        var line = 0
        while start <= units.count {
            var end = start
            while end < units.count, units[end] != 0x0A { end += 1 }
            var contentEnd = end
            if contentEnd > start, units[contentEnd - 1] == 0x0D { contentEnd -= 1 }
            if units[start..<contentEnd].contains(where: { ![0x20, 0x09].contains($0) }) {
                records.append(JSONLineRecord(
                    number: records.count + 1, line: line, start: start,
                    result: JSONParser.parse(units, from: start, to: contentEnd)
                ))
            }
            start = end + 1
            line += 1
        }
        return records
    }
}

struct JSONSourcePosition: Equatable {
    let line: Int
    let column: Int
    let excerpt: String
    let caret: Int

    init(offset: Int, in text: String) {
        let source = text as NSString
        let location = min(max(0, offset), source.length)
        let prefix = source.substring(to: location)
        let lines = prefix.components(separatedBy: "\n")
        line = lines.count
        let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
        let lineStart = lineRange.location
        column = location - lineStart + 1
        let windowStart = max(lineStart, location - 60)
        let windowEnd = min(NSMaxRange(lineRange), location + 60)
        excerpt = source.substring(with: NSRange(location: windowStart, length: windowEnd - windowStart))
            .trimmingCharacters(in: .newlines)
        caret = location - windowStart
    }
}

/// Outline and status-bar summary for a JSON document, cached per text so SwiftUI redraws stay cheap.
struct JSONInspection {
    let headings: [OutlineHeading]
    let status: String
    let isValid: Bool

    @MainActor private static var cache: (text: String, kind: DocumentKind, value: JSONInspection)?

    @MainActor static func cached(_ text: String, kind: DocumentKind) -> JSONInspection {
        if let cache, cache.kind == kind, cache.text.utf8.elementsEqual(text.utf8) { return cache.value }
        let value = inspect(text, kind: kind)
        cache = (text, kind, value)
        return value
    }

    static func inspect(_ text: String, kind: DocumentKind) -> JSONInspection {
        let headings = JSONOutline.parse(text, kind: kind)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return JSONInspection(headings: [], status: "空 JSON", isValid: true)
        }
        if kind == .jsonLines {
            let records = JSONLines.records(in: text)
            let failed = records.first { if case .failure = $0.result { true } else { false } }
            if let failed, case .failure(let error) = failed.result {
                let position = JSONSourcePosition(offset: error.offset, in: text)
                return JSONInspection(headings: headings, status: "第 \(position.line) 行解析失败", isValid: false)
            }
            return JSONInspection(headings: headings, status: "JSON Lines · \(records.count) 条", isValid: true)
        }
        switch JSONParser.parse(text) {
        case .success(let root):
            let compare = JSONComparison.detect(in: root).map { " · \($0.groups.count) 题 × \($0.variants.count) 个来源" } ?? ""
            return JSONInspection(headings: headings, status: "JSON · " + JSONRenderer.summary(root) + compare, isValid: true)
        case .failure(let error):
            let position = JSONSourcePosition(offset: error.offset, in: text)
            return JSONInspection(headings: headings, status: "第 \(position.line) 行第 \(position.column) 列：\(error.message)", isValid: false)
        }
    }
}

enum JSONOutline {
    static func comparisonHeadings(_ text: String, kind: DocumentKind) -> [OutlineHeading] {
        let comparison: JSONComparison?
        if kind == .jsonLines {
            comparison = JSONComparison.detect(records: JSONLines.records(in: text).compactMap { try? $0.result.get() })
        } else if case .success(let root) = JSONParser.parse(text) {
            comparison = JSONComparison.detect(in: root)
        } else {
            comparison = nil
        }
        guard let comparison else { return [] }
        let first = comparison.groups.first?.start ?? 0
        var headings = [OutlineHeading(id: JSONComparison.headerAnchor, level: 1, title: comparison.title,
                                       range: NSRange(location: first, length: 0))]
        for (index, group) in comparison.groups.prefix(80).enumerated() {
            headings.append(.init(id: JSONComparison.groupAnchor(index), level: 2, title: "\(index + 1) · \(group.title)",
                                  range: NSRange(location: group.start, length: 1)))
        }
        headings.append(.init(id: JSONComparison.treeAnchor, level: 1, title: "完整数据", range: NSRange(location: 0, length: 0)))
        return headings
    }

    static func parse(_ text: String, kind: DocumentKind, limit: Int = 400) -> [OutlineHeading] {
        var headings = comparisonHeadings(text, kind: kind)
        if kind == .jsonLines {
            for record in JSONLines.records(in: text).prefix(limit) {
                let peek = (try? record.result.get()).flatMap { JSONRenderer.label(for: $0) } ?? "解析失败"
                headings.append(.init(id: record.start, level: 1, title: "第 \(record.number) 条 · \(peek)",
                                      range: NSRange(location: record.start, length: 0)))
            }
            return headings
        }
        guard case .success(let root) = JSONParser.parse(text) else { return [] }
        switch root.value {
        case .object(let members):
            for member in members where headings.count < limit {
                headings.append(.init(id: member.keyRange.location, level: 1, title: member.key, range: member.keyRange))
                if case .object(let children) = member.value.value {
                    for child in children.prefix(60) where headings.count < limit {
                        headings.append(.init(id: child.keyRange.location, level: 2, title: child.key, range: child.keyRange))
                    }
                } else if case .array(let items) = member.value.value, items.contains(where: { JSONRenderer.caption(for: $0) != nil }) {
                    for (offset, item) in items.prefix(60).enumerated() where headings.count < limit {
                        let title = "[\(offset)]" + (JSONRenderer.label(for: item).map { " \($0)" } ?? "")
                        headings.append(.init(id: item.start, level: 2, title: title, range: NSRange(location: item.start, length: 1)))
                    }
                }
            }
        case .array(let items):
            for (offset, item) in items.prefix(limit).enumerated() {
                let title = "[\(offset)]" + (JSONRenderer.label(for: item).map { " \($0)" } ?? "")
                headings.append(.init(id: item.start, level: 1, title: title, range: NSRange(location: item.start, length: 1)))
            }
        default:
            break
        }
        return headings
    }
}

enum JSONFormatter {
    /// Re-indents the document, keeps key order and raw numbers, and writes non-ASCII text unescaped.
    static func pretty(_ text: String, kind: DocumentKind) -> Result<String, JSONParseError> {
        if kind == .jsonLines {
            var lines: [String] = []
            for record in JSONLines.records(in: text) {
                switch record.result {
                case .success(let node): lines.append(serialize(node, indent: nil))
                case .failure(let error): return .failure(error)
                }
            }
            return .success(lines.joined(separator: "\n") + "\n")
        }
        return JSONParser.parse(text).map { serialize($0, indent: "") + "\n" }
    }

    static func serialize(_ node: JSONNode, indent: String?) -> String {
        let inner = indent.map { $0 + "  " }
        let newline = indent == nil ? "" : "\n"
        switch node.value {
        case .object(let members):
            guard !members.isEmpty else { return "{}" }
            let body = members.map { (inner ?? "") + quote($0.key) + (indent == nil ? ":" : ": ") + serialize($0.value, indent: inner) }
            return "{" + newline + body.joined(separator: "," + newline) + newline + (indent ?? "") + "}"
        case .array(let items):
            guard !items.isEmpty else { return "[]" }
            let body = items.map { (inner ?? "") + serialize($0, indent: inner) }
            return "[" + newline + body.joined(separator: "," + newline) + newline + (indent ?? "") + "]"
        case .string(let value): return quote(value)
        case .number(let raw): return raw
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        }
    }

    static func quote(_ value: String) -> String {
        var output = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            default:
                if scalar.value < 0x20 {
                    output += String(format: "\\u%04x", scalar.value)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        return output + "\""
    }
}

/// Reading view for JSON: a foldable tree that translates string values into readable content.
enum JSONRenderer {
    static let arrayLimit = 500

    static func blocks(from text: String, kind: DocumentKind, expandAll: Bool = false) -> String {
        var renderer = Builder(expandAll: expandAll)
        if kind == .jsonLines {
            let records = JSONLines.records(in: text)
            guard !records.isEmpty else { return "" }
            let failed = records.filter { if case .failure = $0.result { true } else { false } }.count
            var output = "<p class=\"json-meta\">JSON Lines · \(records.count) 条记录" + (failed > 0 ? " · \(failed) 行解析失败" : "") + "</p>"
            if let comparison = JSONComparison.detect(records: records.compactMap { try? $0.result.get() }) {
                output += comparison.html(expandAll: expandAll)
                    + "<h2 class=\"jsection\" id=\"section-\(JSONComparison.treeAnchor)\">完整数据</h2>"
            }
            for record in records.prefix(arrayLimit) {
                output += "<section class=\"json-record\" id=\"section-\(record.start)\">"
                switch record.result {
                case .success(let node):
                    output += "<div class=\"json-record-head\">第 \(record.number) 条<span>行 \(record.line + 1)</span></div>"
                    output += "<div class=\"jtree\">" + renderer.root(node) + "</div>"
                case .failure(let error):
                    output += "<div class=\"json-record-head\">第 \(record.number) 条<span>行 \(record.line + 1)</span></div>"
                    output += errorBlock(error, in: text)
                }
                output += "</section>"
            }
            if records.count > arrayLimit {
                output += "<p class=\"json-more\">还有 \(records.count - arrayLimit) 条记录未显示，可在源码中查看。</p>"
            }
            return output
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        switch JSONParser.parse(text) {
        case .success(let node):
            let tree = "<div class=\"jtree\">" + renderer.root(node) + "</div>"
            if let comparison = JSONComparison.detect(in: node) {
                return comparison.html(expandAll: expandAll)
                    + "<h2 class=\"jsection\" id=\"section-\(JSONComparison.treeAnchor)\">完整数据</h2>"
                    + "<p class=\"json-meta\">\(summary(node))</p>" + tree
            }
            return "<p class=\"json-meta\">\(summary(node))</p>" + tree
        case .failure(let error):
            return errorBlock(error, in: text)
        }
    }

    static func summary(_ node: JSONNode) -> String {
        switch node.value {
        case .object(let members): "对象 · \(members.count) 个字段"
        case .array(let items): "数组 · \(items.count) 项"
        default: "单个值"
        }
    }

    /// Identity of a record such as "模型 A · 今天天气怎么样", from name-like and topic-like fields.
    static func caption(for node: JSONNode) -> String? {
        guard case .object(let members) = node.value else { return nil }
        func short(_ key: String) -> String? {
            guard let member = members.first(where: { $0.key.lowercased() == key }),
                  case .string(let value) = member.value.value else { return nil }
            let line = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            return line.isEmpty || line.count > 120 ? nil : line
        }
        let name = ["site_name", "name", "title", "model", "source", "site"].lazy.compactMap(short).first
        let topic = ["query", "question", "prompt", "input", "instruction"].lazy.compactMap(short).first
        let parts = [name, topic].compactMap { $0 }
        return parts.isEmpty ? nil : clipped(parts.joined(separator: " · "), 40)
    }

    /// Short human label for a record: its caption, the first short value, or its field names.
    static func label(for node: JSONNode) -> String? {
        switch node.value {
        case .object(let members):
            if let caption = caption(for: node) { return caption }
            let preferred = ["id", "qid", "key"]
            let candidates = preferred.compactMap { key in members.first { $0.key.lowercased() == key } } + members
            for member in candidates {
                switch member.value.value {
                case .string(let value) where !value.isEmpty:
                    return clipped(value.replacingOccurrences(of: "\n", with: " "), 36)
                case .number(let raw):
                    return "\(member.key) \(raw)"
                default: continue
                }
            }
            return members.isEmpty ? "{}" : clipped(members.prefix(4).map(\.key).joined(separator: "、"), 36)
        case .array(let items): return "\(items.count) 项"
        case .string(let value): return clipped(value, 36)
        case .number(let raw): return raw
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        }
    }

    /// Readable reading for numbers whose meaning the key gives away: durations in ms, epoch timestamps.
    static func numberHint(key: String, raw: String) -> String? {
        let name = key.lowercased()
        guard let value = Double(raw), value >= 0 else { return nil }
        if name.hasSuffix("_ms") || name.hasSuffix("millis") || name.hasSuffix("latency") || name == "ms" {
            guard value >= 1000 else { return nil }
            let seconds = value / 1000
            if seconds < 60 { return String(format: "%.1f 秒", seconds) }
            let total = Int(seconds.rounded())
            if total < 3600 { return "\(total / 60) 分 \(total % 60) 秒" }
            return "\(total / 3600) 小时 \(total % 3600 / 60) 分"
        }
        let timeLike = name.contains("time") || name.hasSuffix("_at") || name.hasSuffix("date") || name == "ts"
        guard timeLike, !raw.contains("."), !raw.contains("e"), !raw.contains("E") else { return nil }
        let date: Date
        switch raw.count {
        case 13: date = Date(timeIntervalSince1970: value / 1000)
        case 10: date = Date(timeIntervalSince1970: value)
        default: return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Plain-text form used to spot a field that repeats another one, e.g. `response_text` beside `response_md`.
    static func comparable(_ value: String) -> String {
        let marks = CharacterSet(charactersIn: "*_#`>|-~ \t\n\r")
        return String(String.UnicodeScalarView(value.unicodeScalars.filter { !marks.contains($0) }))
    }

    /// Splits `<tag>{json}</tag>` blocks that chat products embed in answers out of the surrounding text.
    static func embeddedBlocks(_ value: String) -> [(text: String, tag: String?, json: JSONNode?)]? {
        let source = value as NSString
        let matches = embeddedTag.matches(in: value, range: NSRange(location: 0, length: source.length))
        var parts: [(text: String, tag: String?, json: JSONNode?)] = []
        var offset = 0
        for match in matches {
            let payload = source.substring(with: match.range(at: 2))
            guard case .success(let node) = JSONParser.parse(payload) else { continue }
            parts.append((source.substring(with: NSRange(location: offset, length: match.range.location - offset)), nil, nil))
            parts.append(("", source.substring(with: match.range(at: 1)), node))
            offset = NSMaxRange(match.range)
        }
        guard parts.contains(where: { $0.json != nil }) else { return nil }
        parts.append((source.substring(from: offset), nil, nil))
        return parts.filter { $0.json != nil || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static let embeddedTag = try! NSRegularExpression(
        pattern: #"<([A-Za-z_][\w:-]*)>\s*([\[{][\s\S]*?[\]}])\s*</\1>"#
    )

    private static func clipped(_ value: String, _ count: Int) -> String {
        value.count > count ? String(value.prefix(count)) + "…" : value
    }

    private static func errorBlock(_ error: JSONParseError, in text: String) -> String {
        let position = JSONSourcePosition(offset: error.offset, in: text)
        let excerpt = position.excerpt as NSString
        let caret = min(position.caret, excerpt.length)
        let before = MarkdownRenderer.escape(excerpt.substring(to: caret))
        let at = caret < excerpt.length ? MarkdownRenderer.escape(excerpt.substring(with: NSRange(location: caret, length: 1))) : "&nbsp;"
        let after = caret < excerpt.length ? MarkdownRenderer.escape(excerpt.substring(from: caret + 1)) : ""
        return """
        <div class="json-error"><strong>JSON 解析失败</strong><span>第 \(position.line) 行，第 \(position.column) 列：\(MarkdownRenderer.escape(error.message))</span>\
        <pre><code>\(before)<mark>\(at)</mark>\(after)</code></pre></div>
        """
    }

    struct Builder {
        let expandAll: Bool

        func root(_ node: JSONNode) -> String {
            switch node.value {
            case .object(let members): return object(members, depth: 0, anchored: true)
            case .array(let items): return array(items, depth: 0, anchored: true)
            default: return row(key: nil, node: node, depth: 0, anchor: nil)
            }
        }

        private func object(_ members: [JSONMember], depth: Int, anchored: Bool) -> String {
            guard !members.isEmpty else { return "<div class=\"jempty\">空对象</div>" }
            // Null and empty fields carry no reading value; gather them into one quiet line.
            let empties = members.filter { isEmpty($0.value) }
            let grouped = empties.count >= 2 ? Set(empties.map(\.keyRange.location)) : []
            let duplicates = repeatedText(in: members)
            var output = members.filter { !grouped.contains($0.keyRange.location) }.map { member in
                let key = "<span class=\"jkey\">\(MarkdownRenderer.escape(member.key))</span>"
                let anchor = anchored ? member.keyRange.location : nil
                if let original = duplicates[member.keyRange.location], case .string(let value) = member.value.value {
                    return fold(id: anchor.map { " id=\"section-\($0)\"" } ?? "", label: key,
                                tag: "与 \(original) 内容相同", peek: "", open: false,
                                body: "<div class=\"jtext\">\(MarkdownRenderer.escape(value))</div>")
                }
                return row(key: key, name: member.key, node: member.value, depth: depth, anchor: anchor)
            }.joined()
            if !grouped.isEmpty {
                let anchors = anchored ? empties.map { "<span id=\"section-\($0.keyRange.location)\"></span>" }.joined() : ""
                let names = empties.map { "<span class=\"jnull\">\(MarkdownRenderer.escape($0.key))</span>" }.joined(separator: "、")
                output += "<div class=\"jrow jnulls\">\(anchors)<span class=\"jkey\">\(empties.count) 个空字段</span><span class=\"jval\">\(names)</span></div>"
            }
            return output
        }

        private func isEmpty(_ node: JSONNode) -> Bool {
            switch node.value {
            case .null: true
            case .string(let value): value.isEmpty
            case .object(let members): members.isEmpty
            case .array(let items): items.isEmpty
            default: false
            }
        }

        /// Long strings that repeat a sibling: maps the repeat's key offset to the key it repeats.
        /// The Markdown copy stays visible; otherwise the first occurrence does.
        private func repeatedText(in members: [JSONMember]) -> [Int: String] {
            var seen: [String: JSONMember] = [:]
            var result: [Int: String] = [:]
            let texts = members.compactMap { member -> (JSONMember, String, Bool)? in
                guard case .string(let value) = member.value.value, value.contains("\n") || value.count >= 20,
                      !isNestedJSON(value), value.range(of: #"^https?://\S+$"#, options: .regularExpression) == nil else { return nil }
                return (member, comparable(value), looksLikeMarkdown(value))
            }
            for (member, key, _) in texts.sorted(by: { $0.2 && !$1.2 }) {
                if let original = seen[key] { result[member.keyRange.location] = original.key }
                else { seen[key] = member }
            }
            return result
        }

        private func array(_ items: [JSONNode], depth: Int, anchored: Bool) -> String {
            guard !items.isEmpty else { return "<div class=\"jempty\">空数组</div>" }
            if let table = table(items, anchored: anchored) { return table }
            var output = items.prefix(arrayLimit).enumerated().map { index, item in
                let caption = JSONRenderer.caption(for: item).map { "<span class=\"jcaption\">\(MarkdownRenderer.escape($0))</span>" } ?? ""
                return row(key: "<span class=\"jkey jindex\">[\(index)]</span>" + caption, node: item, depth: depth,
                           anchor: anchored ? item.start : nil)
            }.joined()
            if items.count > arrayLimit {
                output += "<div class=\"json-more\">还有 \(items.count - arrayLimit) 项未显示，可在源码中查看。</div>"
            }
            return output
        }

        /// Arrays of flat objects read best as a table.
        private func table(_ items: [JSONNode], anchored: Bool) -> String? {
            guard items.count >= 2 else { return nil }
            var columns: [String] = []
            var rows: [(start: Int, cells: [String: JSONNode])] = []
            for item in items.prefix(arrayLimit) {
                guard case .object(let members) = item.value, !members.isEmpty else { return nil }
                var row: [String: JSONNode] = [:]
                for member in members {
                    switch member.value.value {
                    case .object, .array: return nil
                    case .string(let value) where value.count > 400 || isNestedJSON(value): return nil
                    default: break
                    }
                    if !columns.contains(member.key) { columns.append(member.key) }
                    row[member.key] = member.value
                }
                rows.append((item.start, row))
            }
            guard columns.count <= 10 else { return nil }
            let head = "<th class=\"jindex\">#</th>" + columns.map { "<th>\(MarkdownRenderer.escape($0))</th>" }.joined()
            let body = rows.enumerated().map { index, row in
                let id = anchored ? " id=\"section-\(row.start)\"" : ""
                return "<tr\(id)><td class=\"jindex\">\(index)</td>" + columns.map { column in
                    "<td>\(row.cells[column].map { scalar($0, inTable: true, key: column) } ?? "")</td>"
                }.joined() + "</tr>"
            }.joined()
            let more = items.count > arrayLimit ? "<div class=\"json-more\">还有 \(items.count - arrayLimit) 行未显示，可在源码中查看。</div>" : ""
            return "<div class=\"table-scroll\"><table class=\"jtable\"><thead><tr>\(head)</tr></thead><tbody>\(body)</tbody></table></div>" + more
        }

        private func row(key: String?, name: String = "", node: JSONNode, depth: Int, anchor: Int?) -> String {
            let id = anchor.map { " id=\"section-\($0)\"" } ?? ""
            let label = key ?? ""
            switch node.value {
            case .object(let members):
                let captioned = label.contains("jcaption")
                return fold(id: id, label: label, tag: "\(members.count) 个字段",
                            peek: captioned ? "" : members.prefix(4).map(\.key).joined(separator: "、") + (members.count > 4 ? "…" : ""),
                            open: opens(depth: depth, size: members.count), body: object(members, depth: depth + 1, anchored: depth == 0 && anchor != nil))
            case .array(let items):
                if !items.isEmpty, items.count <= 30, items.allSatisfy(isShortScalar) {
                    let chips = items.map { "<span class=\"jchip\">\(scalar($0, inTable: true))</span>" }.joined()
                    return "<div class=\"jrow\"\(id)>\(label)<span class=\"jval jchips\">\(chips)</span></div>"
                }
                return fold(id: id, label: label, tag: "\(items.count) 项", peek: "",
                            open: opens(depth: depth, size: items.count), body: array(items, depth: depth + 1, anchored: depth == 0 && anchor != nil))
            case .string(let raw):
                return string(raw, id: id, label: label, depth: depth)
            default:
                return "<div class=\"jrow\"\(id)>\(label)<span class=\"jval\">\(scalar(node, inTable: false, key: name))</span></div>"
            }
        }

        private func string(_ raw: String, id: String, label: String, depth: Int) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if isNestedJSON(trimmed), case .success(let nested) = JSONParser.parse(trimmed) {
                var inner = Builder(expandAll: expandAll)
                let body: String
                switch nested.value {
                case .object(let members): body = inner.object(members, depth: depth + 1, anchored: false)
                case .array(let items): body = inner.array(items, depth: depth + 1, anchored: false)
                default: body = inner.root(nested)
                }
                return fold(id: id, label: label, tag: "内嵌 JSON · " + summary(nested).replacingOccurrences(of: " · ", with: " "),
                            peek: "", open: opens(depth: depth, size: 1), body: body)
            }
            var value = raw
            var tags: [String] = []
            if let restored = restoredEscapes(raw) {
                value = restored
                tags.append("已还原转义")
            }
            if let parts = embeddedBlocks(value) {
                let markdown = looksLikeMarkdown(value)
                let body = parts.map { part -> String in
                    if let node = part.json, let tag = part.tag {
                        var inner = Builder(expandAll: expandAll)
                        let tree: String
                        switch node.value {
                        case .object(let members): tree = inner.object(members, depth: depth + 1, anchored: false)
                        case .array(let items): tree = inner.array(items, depth: depth + 1, anchored: false)
                        default: tree = inner.root(node)
                        }
                        return "<div class=\"jembed\"><div class=\"jembed-head\">&lt;\(MarkdownRenderer.escape(tag))&gt;<span class=\"jtag\">内嵌 JSON</span></div>\(tree)</div>"
                    }
                    return markdown ? MarkdownRenderer.blocks(from: part.text)
                        : "<div class=\"jtext-plain\">\(MarkdownRenderer.escape(part.text.trimmingCharacters(in: .whitespacesAndNewlines)))</div>"
                }.joined()
                tags.insert(markdown ? "Markdown" : "\(value.count) 字", at: 0)
                tags.append("含内嵌 JSON")
                return fold(id: id, label: label, tag: tags.joined(separator: " · "), peek: "", open: true,
                            body: "<div class=\"\(markdown ? "jmd" : "jtext")\">\(body)</div>")
            }
            if looksLikeMarkdown(value) {
                tags.insert("Markdown", at: 0)
                return fold(id: id, label: label, tag: tags.joined(separator: " · "), peek: "", open: true,
                            body: "<div class=\"jmd\">\(MarkdownRenderer.blocks(from: value))</div>")
            }
            if value.contains("\n") || value.count > 160 {
                return fold(id: id, label: label, tag: (["\(value.count) 字"] + tags).joined(separator: " · "), peek: "", open: true,
                            body: "<div class=\"jtext\">\(MarkdownRenderer.escape(value))</div>")
            }
            return "<div class=\"jrow\"\(id)>\(label)<span class=\"jval\">\(stringHTML(value))</span></div>"
        }

        /// Body of a text value outside the tree, as used by the comparison columns.
        func answer(_ raw: String) -> String {
            let value = restoredEscapes(raw) ?? raw
            let markdown = looksLikeMarkdown(value)
            if let parts = embeddedBlocks(value) {
                return parts.map { part -> String in
                    if let node = part.json, let tag = part.tag {
                        var inner = Builder(expandAll: expandAll)
                        return "<div class=\"jembed\"><div class=\"jembed-head\">&lt;\(MarkdownRenderer.escape(tag))&gt;<span class=\"jtag\">内嵌 JSON</span></div><div class=\"jtree\">\(inner.root(node))</div></div>"
                    }
                    return markdown ? MarkdownRenderer.blocks(from: part.text)
                        : "<div class=\"jtext-plain\">\(MarkdownRenderer.escape(part.text.trimmingCharacters(in: .whitespacesAndNewlines)))</div>"
                }.joined()
            }
            return markdown ? MarkdownRenderer.blocks(from: value)
                : "<div class=\"jtext-plain\">\(MarkdownRenderer.escape(value.trimmingCharacters(in: .whitespacesAndNewlines)))</div>"
        }

        private func fold(id: String, label: String, tag: String, peek: String, open: Bool, body: String) -> String {
            let peekHTML = peek.isEmpty ? "" : "<span class=\"jpeek\">\(MarkdownRenderer.escape(peek))</span>"
            return "<details class=\"jnode\"\(id)\(open || expandAll ? " open" : "")><summary>\(label)<span class=\"jtag\">\(MarkdownRenderer.escape(tag))</span>\(peekHTML)</summary><div class=\"jbody\">\(body)</div></details>"
        }

        private func opens(depth: Int, size: Int) -> Bool {
            depth < 2 || size <= 3
        }

        private func scalar(_ node: JSONNode, inTable: Bool, key: String = "") -> String {
            switch node.value {
            case .string(let value): return inTable ? MarkdownRenderer.escape(value) : stringHTML(value)
            case .number(let raw):
                let hint = numberHint(key: key, raw: raw).map { "<span class=\"jhint\">\($0)</span>" } ?? ""
                return "<span class=\"jnum\">\(MarkdownRenderer.escape(raw))</span>\(hint)"
            case .bool(let value): return "<span class=\"jlit\">\(value)</span>"
            case .null: return "<span class=\"jlit\">null</span>"
            case .object(let members): return "<span class=\"jlit\">{\(members.count)}</span>"
            case .array(let items): return "<span class=\"jlit\">[\(items.count)]</span>"
            }
        }

        private func stringHTML(_ value: String) -> String {
            if value.isEmpty { return "<span class=\"jlit\">空字符串</span>" }
            if value.range(of: #"^https?://\S+$"#, options: .regularExpression) != nil {
                let escaped = MarkdownRenderer.escape(value)
                return "<a href=\"\(escaped)\">\(escaped)</a>"
            }
            return MarkdownRenderer.escape(value)
        }

        private func isShortScalar(_ node: JSONNode) -> Bool {
            switch node.value {
            case .object, .array: false
            case .string(let value): value.count <= 40 && !value.contains("\n")
            default: true
            }
        }
    }

    static func isNestedJSON(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let last = trimmed.last, trimmed.count >= 2 else { return false }
        return (first == "{" && last == "}") || (first == "[" && last == "]")
    }

    /// Text that was escaped twice keeps literal `\n` sequences after decoding; turn them back into line breaks.
    static func restoredEscapes(_ value: String) -> String? {
        guard !value.contains("\n"), value.components(separatedBy: "\\n").count > 2 else { return nil }
        return value
            .replacingOccurrences(of: "\\r\\n", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\t", with: "\t")
            .replacingOccurrences(of: "\\\"", with: "\"")
    }

    static func looksLikeMarkdown(_ value: String) -> Bool {
        let lines = value.components(separatedBy: "\n")
        let structured = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return MarkdownRenderer.heading(from: trimmed) != nil
                || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("> ")
                || trimmed.hasPrefix("```") || trimmed.hasPrefix("|")
                || trimmed.range(of: #"^\d+[.)]\s"#, options: .regularExpression) != nil
        }.count
        if lines.count > 1, structured > 0 { return true }
        return value.range(of: #"\*\*[^*\n]+\*\*|\[[^\]\n]+\]\([^)\s]+\)|`[^`\n]+`"#, options: .regularExpression) != nil
    }
}
