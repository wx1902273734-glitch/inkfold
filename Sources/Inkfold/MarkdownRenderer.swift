import Foundation

struct RenderTheme: Equatable, Sendable {
    let paper: Paper
    let texture: Bool
    let contentWidth: ContentWidth
    let font: PreviewFont

    init(paper: Paper, texture: Bool = true, contentWidth: ContentWidth, font: PreviewFont = .serif) {
        self.paper = paper
        self.texture = texture && paper.hasTexture
        self.contentWidth = contentWidth
        self.font = font
    }

    init(isDark: Bool, contentWidth: ContentWidth, font: PreviewFont = .serif) {
        self.init(paper: isDark ? .ink : .white, texture: false, contentWidth: contentWidth, font: font)
    }

    var isDark: Bool { paper.isDark }
    var background: String { paper.background }
    var foreground: String { paper.foreground }
    var secondary: String { paper.secondary }
    var rule: String { paper.rule }
    var accent: String { paper.accent }
    var selection: String { paper.selection }
    var codeBackground: String { paper.codeBackground }
    var codeInk: String { paper.codeInk }
    var textureCSS: String {
        guard texture, let url = PaperTexture.dataURL(paper) else { return "" }
        return "background-image: url(\(url)); background-size: \(Int(PaperTexture.points))px;"
    }
}

enum ContentWidth: String, CaseIterable, Identifiable {
    case reading
    case wide
    case fluid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reading: "阅读 760"
        case .wide: "宽屏 1120"
        case .fluid: "铺满窗口"
        }
    }

    var symbol: String {
        switch self {
        case .reading: "rectangle.inset.filled"
        case .wide: "rectangle"
        case .fluid: "arrow.left.and.right"
        }
    }

    var cssValue: String {
        switch self {
        case .reading: "760px"
        case .wide: "1120px"
        case .fluid: "none"
        }
    }

    var points: CGFloat? {
        switch self {
        case .reading: 760
        case .wide: 1120
        case .fluid: nil
        }
    }
}

enum MarkdownRenderer {
    static func page(
        text: String, theme: RenderTheme, forPDF: Bool = false, mapsSource: Bool = false,
        selectionRevision: String? = nil, tableLayouts: [String: TableLayout] = [:],
        kind: DocumentKind = .markdown, expandAll: Bool = false
    ) -> String {
        let body = kind.isJSON
            ? JSONRenderer.blocks(from: text, kind: kind, expandAll: expandAll || forPDF)
            : blocks(from: text, mapsSource: mapsSource && !forPDF, tableLayouts: tableLayouts)
        let pdfPolicy = forPDF
            ? #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src file: data:">"#
            : ""
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        \(selectionRevision.map { "<meta name=\"inkfold-selection-revision\" content=\"\(escapeAttribute($0))\">" } ?? "")
        \(pdfPolicy)
        <style>
        :root { color-scheme: \(theme.isDark ? "dark" : "light"); }
        * { box-sizing: border-box; }
        html, body { margin: 0; min-height: 100%; color: \(theme.foreground); }
        html { background-color: \(theme.background); \(forPDF ? "" : theme.textureCSS) }
        body { font-family: \(theme.font.cssFamily); font-size: 17px; line-height: 1.72; overflow-wrap: anywhere; }
        \(mapsSource ? """
        ::selection { background: \(theme.selection); color: inherit; }
        html.inkfold-highlight ::selection { background: transparent; }
        ::highlight(inkfold-selection) { background-color: \(theme.selection); color: inherit; }
        """ : "")
        article { width: calc(100% - 64px); max-width: \(theme.contentWidth.cssValue); margin: 0 auto; padding: 44px 0 88px; }
        h1, h2, h3, h4, h5, h6 { font-family: inherit; line-height: 1.25; letter-spacing: -0.015em; margin: 1.65em 0 0.65em; }
        h1 { font-size: 2.15rem; margin-top: 0; }
        h2 { font-size: 1.55rem; padding-bottom: 0.28em; border-bottom: 1px solid \(theme.rule); }
        h3 { font-size: 1.22rem; }
        p { margin: 0.85em 0; }
        a { color: \(theme.accent); text-decoration-thickness: 1px; text-underline-offset: 0.18em; }
        blockquote { margin: 1.25em 0; padding: 0.1em 0 0.1em 1em; color: \(theme.secondary); border-left: 3px solid \(theme.accent); }
        code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.88em; background: \(theme.codeBackground); padding: 0.14em 0.32em; border-radius: 4px; }
        pre { overflow-x: auto; padding: 1em 1.1em; background: \(theme.codeBackground); border: 1px solid \(theme.rule); border-radius: 8px; line-height: 1.55; }
        pre code { padding: 0; background: transparent; }
        table { width: 100%; border-collapse: collapse; margin: 1.25em 0; font-family: inherit; font-size: 0.92em; }
        th, td { padding: 0.62em 0.75em; border: 1px solid \(theme.rule); text-align: left; vertical-align: top; }
        th { background: \(theme.codeBackground); font-weight: 650; }
        td > p:first-child, th > p:first-child { margin-top: 0; }
        td p, th p { margin: 0.45em 0; }
        td ul, td ol { margin: 0.3em 0 0.5em; padding-left: 1.25em; }
        td li { margin: 0.18em 0; }
        td li > ul, td li > ol { margin: 0.15em 0; }
        td code { white-space: nowrap; }
        table[data-custom-width] { table-layout: fixed; }
        table[data-custom-width] th, table[data-custom-width] td { min-width: 0; overflow-wrap: anywhere; }
        @media screen {
            .table-scroll { max-width: 100%; overflow-x: auto; margin: 1.25em 0; }
            .table-scroll table { margin: 0; }
            th, td { min-width: 7em; }
            th.col-blank, td.col-blank { min-width: 4.5em; }
            th.col-short, td.col-short { min-width: 5em; }
            td.rich { min-width: 14em; }
            th.col-blank, th.col-short { overflow-wrap: normal; }
        }
        .missing-image { display: block; padding: .6em .8em; border: 1px dashed \(theme.rule); color: \(theme.secondary); font-size: .9em; }
        img { display: block; max-width: 100%; height: auto; margin: 1.4em auto; border-radius: 6px; }
        hr { border: 0; border-top: 1px solid \(theme.rule); margin: 2em 0; }
        li { margin: 0.3em 0; }
        input[type="checkbox"] { accent-color: \(theme.accent); margin-right: 0.45em; }
        .empty { color: \(theme.secondary); font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
        \(kind.isJSON ? jsonStyle(theme) : "")
        @media (max-width: 640px) { article { width: calc(100% - 32px); padding-top: 24px; } }
        @media print {
            :root { color-scheme: light; }
            html, body { background: white; background-image: none; color: #20211F; min-height: 0; }
            body { font-size: 11pt; line-height: 1.55; overflow-wrap: anywhere; }
            article { width: 100%; max-width: none; padding: 0; }
            h1 { font-size: 22pt; }
            h2 { font-size: 16pt; }
            h3 { font-size: 13pt; }
            h1, h2, h3, h4, h5, h6 { break-after: avoid; }
            p, li { orphans: 3; widows: 3; }
            table { table-layout: fixed; }
            thead { display: table-header-group; }
            tr, img { break-inside: avoid; }
            img { max-height: 650pt; object-fit: contain; }
            pre { white-space: pre-wrap; overflow: visible; break-inside: avoid; }
            blockquote { color: #494B46; }
            .empty { display: none; }
            details.jnode > summary { list-style: none; }
            .jbody, .jtext, .jmd { break-inside: auto; }
            .jcompare { width: auto; margin-left: 0; transform: none; }
            .jcmp-cols { grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); }
        }
        </style>
        </head>
        <body><article>\(body.isEmpty ? "<p class=\"empty\">\(kind.isJSON ? "JSON 内容为空。" : "开始输入后，预览会显示在这里。")</p>" : body)</article></body>
        </html>
        """
    }

    private static func jsonStyle(_ theme: RenderTheme) -> String {
        """
        .json-meta { margin: 0 0 1.1em; color: \(theme.secondary); font: 500 12.5px -apple-system, BlinkMacSystemFont, sans-serif; letter-spacing: .02em; }
        .jtree { font-size: 15px; line-height: 1.6; }
        .jrow, .jnode > summary { display: flex; align-items: baseline; gap: .7em; padding: .32em .5em .32em 1.35em; border-radius: 6px; }
        .jrow { flex-wrap: wrap; }
        .jnode > summary { cursor: default; list-style: none; position: relative; }
        .jnode > summary::-webkit-details-marker { display: none; }
        .jnode > summary::before { content: ""; position: absolute; left: .45em; top: .78em; border: 4px solid transparent; border-left: 5px solid \(theme.secondary); transition: transform .12s ease-out; transform-origin: 2px 4px; }
        .jnode[open] > summary::before { transform: rotate(90deg); }
        .jnode > summary:hover, .jrow:hover { background: \(theme.codeBackground); }
        .jbody { margin-left: .95em; padding-left: .55em; border-left: 1px solid \(theme.rule); }
        .jkey { flex: none; font: 600 13px ui-monospace, SFMono-Regular, Menlo, monospace; color: \(theme.secondary); }
        .jindex { color: \(theme.secondary); font-weight: 500; opacity: .75; }
        .jval { min-width: 0; overflow-wrap: anywhere; white-space: pre-wrap; }
        .jnum { color: \(theme.accent); font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: .9em; }
        .jlit { color: \(theme.secondary); font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: .86em; }
        .jtag { flex: none; padding: 0 .5em; border-radius: 4px; background: \(theme.codeBackground); color: \(theme.secondary); font: 500 11.5px -apple-system, BlinkMacSystemFont, sans-serif; line-height: 1.7; }
        .jpeek { min-width: 0; color: \(theme.secondary); font-size: .85em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; opacity: .8; }
        .jnode[open] > summary > .jpeek { display: none; }
        .jtext { margin: .1em 0 .5em 1.35em; padding: .7em .95em; white-space: pre-wrap; overflow-wrap: anywhere; background: \(theme.codeBackground); border-radius: 8px; font-size: .95em; }
        .jmd { margin: 0 0 .6em 1.35em; }
        .jmd > :first-child { margin-top: .5em; }
        .jmd h1 { font-size: 1.6rem; margin-top: .6em; }
        .jchips { display: inline-flex; flex-wrap: wrap; gap: .35em; }
        .jchip { padding: 0 .55em; border: 1px solid \(theme.rule); border-radius: 5px; font-size: .9em; }
        .jcaption { min-width: 0; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .jhint { margin-left: .6em; color: \(theme.secondary); font: 12px -apple-system, BlinkMacSystemFont, sans-serif; }
        .jnulls { opacity: .62; }
        .jnulls .jval { font: 12.5px ui-monospace, SFMono-Regular, Menlo, monospace; color: \(theme.secondary); }
        .jembed { margin: .8em 0; padding: .35em .2em .35em 0; border: 1px solid \(theme.rule); border-radius: 8px; }
        .jembed-head { display: flex; gap: .6em; align-items: baseline; padding: 0 .75em .2em; color: \(theme.secondary); font: 600 12.5px ui-monospace, SFMono-Regular, Menlo, monospace; }
        .jembed .table-scroll { margin: .2em .6em .3em; width: auto; }
        .jtext-plain { white-space: pre-wrap; margin: .2em 0; }
        .jtext > .jembed { background: transparent; }
        .jsection { margin: 1.6em 0 .7em; font-size: 1.25rem; }
        .jcompare { width: min(calc(100vw - 64px), 1480px); margin-left: 50%; transform: translateX(-50%); }
        .jcompare > .jsection { margin-top: .2em; }
        .jcmp-note { margin: -.2em 0 1.2em; color: \(theme.secondary); font: 12.5px -apple-system, BlinkMacSystemFont, sans-serif; }
        .jcmp-note code { font-size: 11.5px; }
        .jcmp-group { margin: 0 0 2.2em; border-radius: 10px; }
        .jcmp-q { display: flex; gap: .65em; align-items: baseline; margin-bottom: .75em; font-size: 1.08rem; font-weight: 650; line-height: 1.45; text-wrap: pretty; }
        .jcmp-no { flex: none; min-width: 1.7em; padding: 0 .4em; border-radius: 5px; background: \(theme.codeBackground); color: \(theme.secondary); font: 600 12px -apple-system, BlinkMacSystemFont, sans-serif; line-height: 1.8; text-align: center; }
        .jcmp-cols { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 14px; align-items: start; }
        .jcmp-col { min-width: 0; padding: 0 1.1em .6em; border: 1px solid \(theme.rule); border-radius: 10px; }
        .jcmp-head { display: flex; flex-wrap: wrap; gap: .2em .8em; align-items: baseline; padding: .7em 0 .55em; border-bottom: 1px solid \(theme.rule); }
        .jcmp-name { font: 650 14px -apple-system, BlinkMacSystemFont, sans-serif; color: \(theme.accent); }
        .jcmp-meta { color: \(theme.secondary); font: 12px -apple-system, BlinkMacSystemFont, sans-serif; }
        .jcmp-body { font-size: 15.5px; line-height: 1.7; }
        .jcmp-body > :first-child { margin-top: .7em; }
        .jcmp-body h1 { font-size: 1.45rem; margin-top: .8em; }
        .jcmp-body h2 { font-size: 1.22rem; }
        .jcmp-none { padding: .8em 0; color: \(theme.secondary); }
        .jcmp-error { margin: .7em 0 0; padding: .45em .7em; border-radius: 6px; background: rgba(194, 65, 12, .12); color: #C2410C; font-size: .88em; overflow-wrap: anywhere; }
        .jempty, .json-more { padding: .3em .5em .3em 1.35em; color: \(theme.secondary); font-size: .9em; }
        .jbody > .table-scroll, .jtree > .table-scroll { margin: .3em 0 .6em .5em; }
        table.jtable { font-size: .86em; }
        table.jtable td { white-space: pre-wrap; }
        table.jtable .jindex { width: 3em; min-width: 3em; }
        .json-record { margin: 0 0 1.4em; }
        .json-record-head { display: flex; gap: .8em; align-items: baseline; margin-bottom: .3em; padding-bottom: .3em; border-bottom: 1px solid \(theme.rule); font: 600 13px -apple-system, BlinkMacSystemFont, sans-serif; }
        .json-record-head span { color: \(theme.secondary); font-weight: 400; }
        .json-error { display: grid; gap: .4em; padding: 1em 1.15em; border: 1px solid \(theme.rule); border-left: 3px solid #C2410C; border-radius: 8px; }
        .json-error span { color: \(theme.secondary); font-size: .92em; }
        .json-error pre { margin: .3em 0 0; white-space: pre-wrap; }
        .json-error mark { background: #C2410C; color: white; border-radius: 2px; }
        .inkfold-flash { animation: inkfold-target 1.4s ease-out; }
        @keyframes inkfold-target { from { background: \(theme.selection); } to { background: transparent; } }
        """
    }

    static func blocks(from markdown: String, mapsSource: Bool = false, tableLayouts: [String: TableLayout] = [:]) -> String {
        let mappedLines = mapsSource ? sourceLines(in: markdown) : []
        let lines = mapsSource ? mappedLines.map(\.text)
            : markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
        var output: [String] = []
        var tableOccurrences: [String: Int] = [:]
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if let fence = openFence(trimmed) {
                let language = String(trimmed.dropFirst(fence.count)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count, !closesFence(lines[index].trimmingCharacters(in: .whitespaces), fence) {
                    code.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                let className = language.isEmpty ? "" : " class=\"language-\(escapeAttribute(language))\""
                output.append("<pre><code\(className)>\(escape(code.joined(separator: "\n")))</code></pre>")
                continue
            }

            if let heading = heading(from: line) {
                let content = inline(heading.title)
                if mapsSource, let mapped = mappedInline(heading.title, line: mappedLines[index]),
                   mapped.plainHTML == content {
                    output.append("<h\(heading.level) id=\"section-\(index)\" data-source-block=\"\(index)\">\(mapped.html)</h\(heading.level)>")
                } else {
                    output.append("<h\(heading.level) id=\"section-\(index)\">\(content)</h\(heading.level)>")
                }
                index += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                output.append("<hr>")
                index += 1
                continue
            }

            if index + 1 < lines.count, isTableSeparator(lines[index + 1]), line.contains("|") {
                let headerLine = index
                let headers = tableCells(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count, lines[index].contains("|"), heading(from: lines[index]) == nil, openFence(lines[index].trimmingCharacters(in: .whitespaces)) == nil {
                    rows.append(tableCells(lines[index]))
                    index += 1
                }
                // Columns left blank in every row (template placeholders) stay narrow instead of taking 7em each.
                let blank = Set(headers.indices.filter { column in
                    !rows.isEmpty && rows.allSatisfy { column >= $0.count || $0[column].isEmpty }
                })
                // Short label columns give their width to columns holding paragraphs and lists.
                let plain = { (value: String) in value.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }
                let short = Set(headers.indices.filter { column in
                    !blank.contains(column) && ([headers] + rows).allSatisfy { column >= $0.count || plain($0[column]).count <= 8 }
                })
                func cell(_ tag: String, _ column: Int, _ value: String) -> String {
                    let html = inline(value, blocks: true)
                    var classes: [String] = []
                    if blank.contains(column) { classes.append("col-blank") }
                    if short.contains(column) { classes.append("col-short") }
                    if html.contains("<ul>") || html.contains("<ol>") || html.contains("<p>") { classes.append("rich") }
                    let attribute = classes.isEmpty ? "" : " class=\"\(classes.joined(separator: " "))\""
                    return "<\(tag)\(attribute)>\(html)</\(tag)>"
                }
                let headHTML = headers.enumerated().map { cell("th", $0.offset, $0.element) }.joined()
                let bodyHTML = rows.map { row in
                    "<tr>" + row.enumerated().map { cell("td", $0.offset, $0.element) }.joined() + "</tr>"
                }.joined()
                var identityAttributes = ""
                var sizing = ""
                var columns = ""
                if mapsSource || !tableLayouts.isEmpty {
                    let fingerprint = TableLayout.identity(for: lines[headerLine..<index].joined(separator: "\n"))
                    let occurrence = tableOccurrences[fingerprint, default: 0]
                    tableOccurrences[fingerprint] = occurrence + 1
                    let identity = "\(fingerprint)-\(occurrence)"
                    if mapsSource {
                        identityAttributes = " id=\"table-\(headerLine)\" data-table-key=\"\(identity)\""
                    }
                    if let layout = tableLayouts[identity], layout.columns.count == headers.count {
                        sizing = " data-custom-width style=\"width:\(layout.width)%;min-width:\(layout.minimumWidth)px\""
                        columns = "<colgroup>" + layout.columns.map { "<col style=\"width:\($0)%\">" }.joined() + "</colgroup>"
                    }
                }
                output.append("<div class=\"table-scroll\"\(identityAttributes)><table\(sizing)>\(columns)<thead><tr>\(headHTML)</tr></thead><tbody>\(bodyHTML)</tbody></table></div>")
                continue
            }

            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    quote.append(String(candidate.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                output.append("<blockquote>\(quote.map { inline($0) }.joined(separator: "<br>"))</blockquote>")
                continue
            }

            if listItem(from: line) != nil {
                let ordered = listItem(from: line)?.ordered == true
                let tag = ordered ? "ol" : "ul"
                var items: [String] = []
                while index < lines.count, let item = listItem(from: lines[index]), item.ordered == ordered {
                    let content: String
                    if item.text.hasPrefix("[ ] ") || item.text.lowercased().hasPrefix("[x] ") {
                        let checked = item.text.lowercased().hasPrefix("[x] ")
                        let remainder = String(item.text.dropFirst(4))
                        content = "<input type=\"checkbox\" disabled \(checked ? "checked" : "")>\(inline(remainder))"
                    } else {
                        content = inline(item.text)
                    }
                    if mapsSource, let mapped = mappedInline(item.text, line: mappedLines[index], fromEnd: true),
                       !content.hasPrefix("<input"), mapped.plainHTML == content {
                        items.append("<li data-source-block=\"\(index)\" data-list-editable=\"true\">\(mapped.html)</li>")
                    } else {
                        items.append("<li>\(content)</li>")
                    }
                    index += 1
                }
                output.append("<\(tag)>\(items.joined())</\(tag)>")
                continue
            }

            let firstLine = index
            var paragraph = [trimmed]
            index += 1
            while index < lines.count {
                let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                if candidate.isEmpty || startsBlock(candidate, next: index + 1 < lines.count ? lines[index + 1] : nil) {
                    break
                }
                paragraph.append(candidate)
                index += 1
            }
            let plainText = paragraph.joined(separator: " ")
            let rendered = inline(plainText)
            if mapsSource {
                let parts = zip(paragraph, mappedLines[firstLine..<index]).compactMap { mappedInline($0.0, line: $0.1) }
                if parts.count == paragraph.count, parts.map(\.plainHTML).joined(separator: " ") == rendered {
                    let listEditable = paragraph.count == 1 ? " data-list-editable=\"true\"" : ""
                    output.append("<p data-source-block=\"\(firstLine)\"\(listEditable)>\(parts.map(\.html).joined(separator: " "))</p>")
                    continue
                }
            }
            output.append("<p>\(rendered)</p>")
        }

        return output.joined(separator: "\n")
    }

    private static let mappedMarks = try! NSRegularExpression(
        pattern: #"\*\*([^*]+)\*\*|(?<!\*)\*([^*]+)\*(?!\*)|~~([^~]+)~~|`([^`]+)`"#
    )

    private static func mappedInline(
        _ value: String, line: (text: String, start: Int), fromEnd: Bool = false
    ) -> (html: String, plainHTML: String)? {
        let leading = (line.text as NSString).range(of: value, options: fromEnd ? [.literal, .backwards] : .literal)
        guard leading.location != NSNotFound, !value.contains("\0") else { return nil }
        let start = line.start + leading.location
        let source = value as NSString
        var html = ""
        var plainHTML = ""
        func append(_ range: NSRange, tag: String? = nil, mark: String? = nil) {
            guard range.length > 0 else { return }
            let content = escape(source.substring(with: range))
            let open = tag.map { "<\($0)>" } ?? ""
            let close = tag.map { "</\($0)>" } ?? ""
            let format = mark.map { " data-mark=\"\($0)\"" } ?? ""
            html += "\(open)<span data-source-start=\"\(start + range.location)\" data-source-length=\"\(range.length)\"\(format)>\(content)</span>\(close)"
            plainHTML += open + content + close
        }
        let fullRange = NSRange(location: 0, length: source.length)
        let matches = mappedMarks.matches(in: value, range: fullRange)
        let formats = [("strong", "bold"), ("em", "italic"), ("del", "strike"), ("code", "code")]
        var offset = 0
        for match in matches {
            append(NSRange(location: offset, length: match.range.location - offset))
            if let index = formats.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound }) {
                append(match.range(at: index + 1), tag: formats[index].0, mark: formats[index].1)
            }
            offset = NSMaxRange(match.range)
        }
        append(NSRange(location: offset, length: source.length - offset))
        return (html, plainHTML)
    }

    private static func sourceLines(in markdown: String) -> [(text: String, start: Int)] {
        let source = markdown as NSString
        var lines: [(text: String, start: Int)] = []
        var start = 0
        while start < source.length {
            let search = NSRange(location: start, length: source.length - start)
            let delimiter = source.rangeOfCharacter(from: .newlines, range: search)
            if delimiter.location == NSNotFound { break }
            lines.append((source.substring(with: NSRange(location: start, length: delimiter.location - start)), start))
            start = NSMaxRange(delimiter)
            if source.character(at: delimiter.location) == 13, start < source.length, source.character(at: start) == 10 {
                start += 1
            }
        }
        lines.append((source.substring(from: start), start))
        return lines
    }

    static func openFence(_ line: String) -> String? {
        guard let marker = line.first, marker == "~" || marker == "\u{60}" else { return nil }
        let run = line.prefix { $0 == marker }
        return run.count >= 3 ? String(run) : nil
    }

    static func closesFence(_ line: String, _ fence: String) -> Bool {
        line.hasPrefix(fence) && line.allSatisfy { $0 == fence.first }
    }

    static func heading(from line: String) -> (level: Int, title: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }
        let rest = trimmed.dropFirst(hashes.count)
        guard (1...6).contains(hashes.count), rest.first?.isWhitespace == true else {
            return nil
        }
        return (hashes.count, String(rest).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"\s+#+$"#, with: "", options: .regularExpression))
    }

    private static func listItem(from line: String) -> (ordered: Bool, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return (false, String(trimmed.dropFirst(2)))
        }
        guard let match = trimmed.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) else {
            return nil
        }
        return (true, String(trimmed[match.upperBound...]))
    }

    private static func startsBlock(_ line: String, next: String?) -> Bool {
        heading(from: line) != nil ||
            listItem(from: line) != nil ||
            line.hasPrefix(">") ||
            line.hasPrefix("```") ||
            line.hasPrefix("~~~") ||
            isHorizontalRule(line) ||
            (next.map(isTableSeparator) == true && line.contains("|"))
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        return compact.count >= 3 && Set(compact).count == 1 && ["-", "*", "_"].contains(String(compact.first!))
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = tableCells(line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            cell.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil
        }
    }

    private static func tableCells(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        return value.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static let inlineTags = ["b", "strong", "i", "em", "u", "s", "del", "code", "mark", "sub", "sup"]
    private static let blockTags = ["p", "ul", "ol", "li"]

    /// Restores attribute-free formatting tags that exported documents (such as knowledge-base tables) embed,
    /// when every such tag in the text is balanced. Anything else, including attributes and scripts, stays escaped.
    private static func allowingSafeTags(_ value: String, blocks: Bool) -> String {
        let names = inlineTags + (blocks ? blockTags : [])
        let pattern = "&lt;(/?)(" + names.joined(separator: "|") + ")&gt;"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return value }
        let range = NSRange(location: 0, length: (value as NSString).length)
        let matches = regex.matches(in: value, range: range)
        guard !matches.isEmpty else { return value }
        var depth: [String: Int] = [:]
        for match in matches {
            let name = (value as NSString).substring(with: match.range(at: 2)).lowercased()
            let closing = match.range(at: 1).length > 0
            depth[name, default: 0] += closing ? -1 : 1
            if depth[name, default: 0] < 0 { return value }
        }
        guard depth.values.allSatisfy({ $0 == 0 }) else { return value }
        return regex.stringByReplacingMatches(in: value, range: range, withTemplate: "<$1$2>")
    }

    private static func inline(_ source: String, blocks: Bool = false) -> String {
        var value = escape(source)
        value = replacing(#"!\[([^\]]*)\]\(([^\s)]+)(?:\s+&quot;([^&]*)&quot;)?\)"#, in: value, template: #"<img src="$2" alt="$1">"#)
        value = replacing(#"\[([^\]]+)\]\(([^\s)]+)(?:\s+&quot;([^&]*)&quot;)?\)"#, in: value, template: #"<a href="$2">$1</a>"#)
        value = replacing(#"`([^`]+)`"#, in: value, template: #"<code>$1</code>"#)
        value = replacing(#"\*\*([^*]+)\*\*"#, in: value, template: #"<strong>$1</strong>"#)
        value = replacing(#"__([^_]+)__"#, in: value, template: #"<strong>$1</strong>"#)
        value = replacing(#"(?<!\*)\*([^*]+)\*(?!\*)"#, in: value, template: #"<em>$1</em>"#)
        value = replacing(#"~~([^~]+)~~"#, in: value, template: #"<del>$1</del>"#)
        value = replacing(#"(?i)&lt;br\s*/?&gt;"#, in: value, template: "<br>")
        return allowingSafeTags(value, blocks: blocks)
    }

    private static func replacing(_ pattern: String, in value: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }
        let range = NSRange(location: 0, length: (value as NSString).length)
        return regex.stringByReplacingMatches(in: value, range: range, withTemplate: template)
    }

    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func escapeAttribute(_ value: String) -> String {
        escape(value).replacingOccurrences(of: "'", with: "&#39;")
    }
}
