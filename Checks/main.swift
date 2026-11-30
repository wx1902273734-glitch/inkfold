import Foundation

private var failures: [String] = []

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        failures.append(message)
    }
}

let source = """
# Title

- [x] Done

| A | B |
| --- | --- |
| 1 | 2 |

```swift
print("ok")
```
"""

let html = MarkdownRenderer.blocks(from: source)
check(html.contains("<h1 id=\"section-0\">Title</h1>"), "heading rendering")
check(html.contains("type=\"checkbox\""), "task rendering")
check(html.contains("<table>"), "table rendering")
check(html.contains("language-swift"), "code language rendering")
check(html.contains("&quot;ok&quot;"), "code escaping")

let looseTable = MarkdownRenderer.blocks(from: "| A | B |\n|-|-|\n| one<br/>two | value |")
check(looseTable.contains("<table>"), "loose table separator rendering")
check(looseTable.contains("one<br>two"), "safe table line break rendering")

let kuTable = MarkdownRenderer.blocks(from: "|<b>模块</b>|<b>说明</b>|空|\n|-|-|-|\n|入口|<p><code>新增</code><b>反问</b></p><ul><li><b>时机：</b>回答后</li></ul>||")
check(kuTable.contains("<th class=\"col-short\"><b>模块</b></th>") && kuTable.contains("<td class=\"rich\"><p><code>新增</code><b>反问</b></p><ul><li><b>时机：</b>回答后</li></ul></td>"),
      "balanced formatting tags in table cells render as HTML")
check(kuTable.contains("<th class=\"col-blank\">空</th>"), "columns blank in every row are marked")
check(MarkdownRenderer.blocks(from: "正文 <b>粗</b> 和 <p>段</p>").contains("<b>粗</b> 和 &lt;p&gt;段&lt;/p&gt;"), "block tags stay escaped outside tables")
check(MarkdownRenderer.blocks(from: "用 <b> 标签加粗").contains("&lt;b&gt;"), "unbalanced tags stay as text")
check(MarkdownRenderer.blocks(from: "|a|\n|-|\n|<b onclick=\"x\">y</b>|").contains("&lt;b onclick"), "tags with attributes stay escaped")
let unsafeHTML = MarkdownRenderer.blocks(from: "<script>alert('x')</script>")
check(!unsafeHTML.contains("<script>"), "raw HTML escaping")
check(unsafeHTML.contains("&lt;script&gt;"), "escaped HTML output")

let headings = OutlineParser.parse("# Same\ntext\n## Same\n")
check(headings.count == 2, "outline count")
check(headings.first?.title == "Same", "outline title")
check(headings[0].range.location != headings[1].range.location, "duplicate heading source positions")

let fixture = "😀\r\n# 重名\r\n~~~~\r\n~~~\r\n# 示例\r\n~~~~\r\n##\t重名 ###"
let outline = OutlineParser.parse(fixture)
check(outline.map(\.id) == [1, 6], "line anchors exclude fenced headings")
check(outline.map(\.title) == ["重名", "重名"], "duplicate titles")
check(outline.last.map { (fixture as NSString).substring(with: $0.range) } == "##\t重名 ###", "UTF-16 source position after CRLF and emoji")
check(MarkdownRenderer.blocks(from: fixture).contains("<h2 id=\"section-6\">重名</h2>"), "preview uses outline line anchor")

let mappedSource = "😀\r\n\r\n   重复一句 & 字\r\n   续行\r\n\r\n重复一句 & 字\n\n**粗体**"
let mappedHTML = MarkdownRenderer.blocks(from: mappedSource, mapsSource: true)
let exactText = mappedSource as NSString
let firstDuplicate = exactText.range(of: "重复一句 & 字")
let lastDuplicate = exactText.range(of: "重复一句 & 字", options: .backwards)
let softLine = exactText.range(of: "续行")
check(mappedHTML.contains("data-source-start=\"\(firstDuplicate.location)\" data-source-length=\"\(firstDuplicate.length)\">重复一句 &amp; 字"), "first duplicate offset after CRLF, indentation and emoji")
check(mappedHTML.contains("data-source-start=\"\(lastDuplicate.location)\" data-source-length=\"\(lastDuplicate.length)\">重复一句 &amp; 字"), "second duplicate resolves to a different offset")
check(mappedHTML.contains("data-source-start=\"\(softLine.location)\" data-source-length=\"\(softLine.length)\">续行"), "soft wrapped source line has its own offset")
check(mappedHTML.contains("data-mark=\"bold\">粗体</span></strong>"), "bold content retains a source map")
check(!MarkdownRenderer.blocks(from: mappedSource).contains("data-source-"), "exports do not include source metadata")
let duplicateSelection = PreviewTextSelection(range: lastDuplicate, run: lastDuplicate, mark: nil, listEditable: true)
let boldEdit = PreviewTextEdit.make(.bold, in: mappedSource, selection: duplicateSelection)
check(boldEdit?.text == exactText.replacingCharacters(in: lastDuplicate, with: "**重复一句 & 字**"),
      "preview bold only modifies the selected duplicate")
if let boldEdit {
    let active = PreviewTextSelection(range: boldEdit.selection, run: boldEdit.selection, mark: .bold, listEditable: true)
    check(PreviewTextEdit.make(.bold, in: boldEdit.text, selection: active)?.text == mappedSource,
          "preview can remove the current inline mark")
    check(PreviewTextEdit.make(.italic, in: boldEdit.text, selection: active) == nil,
          "unsupported inline nesting does not modify source")
}
let listEdit = PreviewTextEdit.make(.unordered, in: mappedSource, selection: duplicateSelection)
if let listEdit {
    let active = PreviewTextSelection(range: listEdit.selection, run: listEdit.selection, mark: nil, listEditable: true)
    check(PreviewTextEdit.make(.ordered, in: listEdit.text, selection: active)?.text
        == exactText.replacingCharacters(in: NSRange(location: lastDuplicate.location, length: 0), with: "1. "),
          "preview switches an existing list marker")
    check(PreviewTextEdit.make(.unordered, in: listEdit.text, selection: active)?.text == mappedSource,
          "preview can toggle a list marker off")
} else {
    check(false, "preview can start an unordered list")
}

let statistics = DocumentStatistics.analyze("Hello world 中文\nNext line")
let firstTable = MarkdownTableInsertion.make(size: .init(columns: 3, rows: 4), in: "保留这段", after: 0)
let secondTable = MarkdownTableInsertion.make(size: .init(columns: 2, rows: 3), in: firstTable.text, after: 0)
let insertedTables = MarkdownRenderer.blocks(from: secondTable.text, mapsSource: true)
check(secondTable.text.hasPrefix("保留这段\n\n"), "table insertion preserves surrounding text")
check(insertedTables.components(separatedBy: "<table>").count - 1 == 2, "multiple inserted tables remain separate")
check(insertedTables.contains("id=\"table-\(secondTable.line)\""), "new table has a preview scrolling anchor")
let insideFence = MarkdownTableInsertion.make(size: .init(columns: 2, rows: 2), in: "~~~\n代码", after: nil)
check(MarkdownRenderer.blocks(from: insideFence.text).contains("<table>"), "table is inserted outside an unclosed fence")
check(statistics.words == 6, "mixed-language word count")
check(statistics.lines == 2, "line count")
check(statistics.characters == 20, "character count")

check(DocumentZoom.adjusted(1, steps: 1) == 1.1, "zoom in step")
check(DocumentZoom.adjusted(1, steps: -1) == 0.9, "zoom out step")
check(DocumentZoom.adjusted(2, steps: 1) == 2, "zoom maximum")
check(DocumentZoom.adjusted(0.5, steps: -1) == 0.5, "zoom minimum")
check(DocumentZoom.percentage(1.25) == 125, "zoom percentage")

let jsonSource = ###"{"q":"\u5317\u4eac 😀","n":1.50,"big":12345678901234567890,"md":"## 结论\n\n- **雨**\n- 风","esc":"第一行\\n第二行\\n第三行","nested":"{\"a\":[1,2]}","list":[{"k":"a","v":1},{"k":"b","v":2}],"z":null}"###
let jsonHTML = JSONRenderer.blocks(from: jsonSource, kind: .json)
check(jsonHTML.contains("北京 😀"), "json unicode escapes and surrogate pairs are decoded")
check(jsonHTML.contains("1.50") && jsonHTML.contains("12345678901234567890"), "json numbers keep their raw text")
check(jsonHTML.contains("<h2 id=\"section-0\">结论</h2>") && jsonHTML.contains("<strong>雨</strong>"), "markdown string values are rendered")
check(jsonHTML.contains("已还原转义") && jsonHTML.contains("第一行\n第二行"), "double escaped line breaks are restored")
check(jsonHTML.contains("内嵌 JSON"), "json inside a string is expanded")
check(jsonHTML.contains("<table class=\"jtable\">"), "array of flat objects renders as a table")
check(!JSONRenderer.blocks(from: #"{"x":"<script>alert(1)</script>"}"#, kind: .json).contains("<script>"), "json values are escaped")
let jsonKeys = (jsonSource as NSString)
let jsonOutline = JSONOutline.parse(jsonSource, kind: .json)
check(jsonOutline.map(\.title) == ["q", "n", "big", "md", "esc", "nested", "list", "z"], "json outline keeps key order")
check(jsonOutline.first.map { jsonKeys.substring(with: $0.range) } == "\"q\"", "json outline maps to the key source range")
check(jsonHTML.contains("id=\"section-\(jsonOutline[3].id)\""), "json outline anchors exist in preview")
if case .failure(let error) = JSONParser.parse("{\n  \"a\": 1\n  \"b\": 2\n}") {
    let position = JSONSourcePosition(offset: error.offset, in: "{\n  \"a\": 1\n  \"b\": 2\n}")
    check(position.line == 3 && position.column == 3, "json error reports line and column")
} else {
    check(false, "json missing comma is rejected")
}
check(JSONFormatter.pretty(#"{"b":1,"a":"中文\"","c":[]}"#, kind: .json) == .success("{\n  \"b\": 1,\n  \"a\": \"中文\\\"\",\n  \"c\": []\n}\n"),
      "json formatting keeps order and writes CJK unescaped")
let jsonLines = "{\"id\":1,\"query\":\"甲\"}\r\n\n{\"id\":2,\n{\"id\":3,\"query\":\"丙\"}"
let jsonLineRecords = JSONLines.records(in: jsonLines)
check(jsonLineRecords.count == 3, "json lines skip blank lines and handle CRLF")
check(JSONOutline.parse(jsonLines, kind: .jsonLines).map(\.title) == ["第 1 条 · 甲", "第 2 条 · 解析失败", "第 3 条 · 丙"],
      "json lines outline labels records")
check(JSONRenderer.blocks(from: jsonLines, kind: .jsonLines).contains("1 行解析失败"), "json lines report broken rows")
let evalJSON = ##"{"results":[{"site_name":"模型甲","query":"天气","response_text":"晴，最高 7 度。\n白天：晴\n夜里：降温明显，注意保暖防寒","response_md":"晴，最高 7 度。\n- **白天**：晴\n- **夜里**：降温明显，注意保暖防寒","total_ms":883087,"error":null,"share_url":null,"tags":[]},{"site_name":"模型乙","query":"天气","answer":"看这里\n<present_files>{\"artifacts\":[{\"name\":\"a.docx\"},{\"name\":\"b.png\"}]}</present_files>\n完毕"}]}"##
let evalHTML = JSONRenderer.blocks(from: evalJSON, kind: .json)
check(evalHTML.contains("3 个空字段") && evalHTML.contains(">share_url<"), "null and empty fields are grouped")
check(evalHTML.contains("与 response_md 内容相同"), "plain text copy of a markdown field is collapsed")
let sameLine = JSONRenderer.blocks(from: #"{"a":"同一句比较长的回答内容，用来检查重复字段","b":"同一句比较长的回答内容，用来检查重复字段","url":"https://x.com/a/b/c","page_url":"https://x.com/a/b/c"}"#, kind: .json)
check(sameLine.contains("与 a 内容相同") && !sameLine.contains("与 url 内容相同"), "identical single-line text folds, URLs do not")
check(evalHTML.contains("<span class=\"jcaption\">模型甲 · 天气</span>"), "records are captioned by name and query")
check(evalHTML.contains("14 分 43 秒"), "millisecond durations get a readable hint")
check(evalHTML.contains("&lt;present_files&gt;") && evalHTML.contains("<table class=\"jtable\">") && !evalHTML.contains("{&quot;artifacts"),
      "json embedded in tags inside text is expanded")
check(JSONOutline.parse(evalJSON, kind: .json).map(\.title).suffix(3) == ["results", "[0] 模型甲 · 天气", "[1] 模型乙 · 天气"], "outline lists captioned records")
check(evalHTML.contains("<div class=\"jcmp-body\"><div class=\"jtext-plain\">看这里"), "comparison falls back to another answer field per record")
let compareJSON = ##"{"sites":[{"key":"a","name":"A"},{"key":"b","name":"B"}],"results":[{"site_name":"模型甲","query_id":"q1","query":"天气","response_md":"**晴**\n- 7 度","total_ms":45425},{"site_name":"模型乙","query_id":"q1","query":"天气","response_md":"","status":"timeout"},{"site_name":"模型甲","query_id":"q2","query":"简爱","response_md":"答 <present_files>{\"artifacts\":[{\"name\":\"a\"},{\"name\":\"b\"}]}</present_files>"},{"site_name":"模型乙","query_id":"q2","query":"简爱","response_md":"先确认"}]}"##
let comparison = JSONComparison.detect(in: try! JSONParser.parse(compareJSON).get())
check(comparison?.groupKey == "query_id" && comparison?.variantKey == "site_name" && comparison?.answerKey == "response_md"
      && comparison?.variants == ["模型甲", "模型乙"] && comparison?.groups.map(\.title) == ["天气", "简爱"], "eval records are grouped by question and source")
let compareHTML = JSONRenderer.blocks(from: compareJSON, kind: .json)
check(compareHTML.contains("对比 · 2 题 × 2 个来源") && compareHTML.contains("<strong>晴</strong>") && compareHTML.contains("45.4 秒"),
      "comparison renders answers and timing")
check(compareHTML.contains("无回答") && compareHTML.contains("status：timeout"), "comparison shows empty answers and failures")
check(JSONRenderer.looksLikeMarkdown("用 `json` 即可"), "single line inline code counts as markdown")
check(JSONRenderer.blocks(from: #"[{"model":"A","query":"x","answer":"1","ttft_ms":950},{"model":"B","query":"x","answer":"2","ttft_ms":1200}]"#, kind: .json).contains("ttft_ms 950 毫秒"),
      "sub-second durations stay visible in the comparison header")
check(compareHTML.contains("&lt;present_files&gt;") && compareHTML.range(of: "完整数据") != nil, "comparison expands embedded json and keeps the full tree")
let compareOutline = JSONOutline.parse(compareJSON, kind: .json)
check(compareOutline.prefix(4).map(\.title) == ["对比 · 2 题 × 2 个来源", "1 · 天气", "2 · 简爱", "完整数据"], "outline starts with comparison groups")
check(compareOutline.prefix(4).allSatisfy { compareHTML.contains("id=\"section-\($0.id)\"") }, "comparison anchors exist")
let compareLines = JSONLines.records(in: "{\"model\":\"A\",\"prompt\":\"p\",\"output\":\"x\"}\n{\"model\":\"B\",\"prompt\":\"p\",\"output\":\"y\"}")
check(JSONComparison.detect(records: compareLines.compactMap { try? $0.result.get() })?.groups.first?.entries.count == 2, "json lines can be compared")
check(JSONOutline.parse(evalJSON, kind: .json).suffix(2).allSatisfy { evalHTML.contains("id=\"section-\($0.id)\"") }, "record outline anchors exist")
check(JSONRenderer.numberHint(key: "timestamp", raw: "1764512345678")?.hasPrefix("2025-11-30") == true, "epoch milliseconds read as a date")
check(JSONRenderer.numberHint(key: "score", raw: "1764512345678") == nil, "unrelated numbers get no hint")

check(DocumentKind(url: URL(fileURLWithPath: "/a/b.JSON")) == .json && DocumentKind(url: URL(fileURLWithPath: "/a/b.ndjson")) == .jsonLines
      && DocumentKind(url: nil) == .markdown, "document kind follows file extension")
check(MarkdownRenderer.page(text: "[1,2]", theme: .init(isDark: false, contentWidth: .reading), forPDF: true, kind: .json).contains(".jtree"),
      "json pages include json styles")

if CommandLine.arguments.count > 1 {
    let targetURL = URL(fileURLWithPath: CommandLine.arguments[1])
    do {
        let target = try String(contentsOf: targetURL, encoding: .utf8)
        let targetHTML = MarkdownRenderer.blocks(from: target)
        let tableCount = targetHTML.components(separatedBy: "<table>").count - 1
        check(tableCount > 0, "target document table rendering")
        check(!targetHTML.contains("|-|-"), "target loose separators are not visible text")
        check(targetHTML.contains("<br>"), "target safe line breaks")
        print("Target render: \(tableCount) tables, \(targetHTML.utf8.count) HTML bytes")
    } catch {
        failures.append("target document could not be read: \(error.localizedDescription)")
    }
}

if failures.isEmpty {
    print("Inkfold core checks passed")
} else {
    for failure in failures {
        fputs("FAIL  \(failure)\n", stderr)
    }
    exit(1)
}
