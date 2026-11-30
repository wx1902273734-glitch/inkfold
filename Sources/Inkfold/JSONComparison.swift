import Foundation

/// Side-by-side reading of eval exports: records that answer the same question from different sources.
/// Detection relies on common field names only, so any export shaped like question × source × answer qualifies.
struct JSONComparison {
    struct Entry {
        let variant: String
        let members: [JSONMember]
        let start: Int
    }

    struct Group {
        let title: String
        let start: Int
        let entries: [Entry]
    }

    let source: String?
    let groupKey: String
    let variantKey: String
    let answerKey: String
    let variants: [String]
    let groups: [Group]

    static let headerAnchor = -1
    static let treeAnchor = -2
    static func groupAnchor(_ index: Int) -> Int { -(index + 10) }

    static let groupKeys = ["query_id", "base_id", "question_id", "qid", "prompt_id", "case_id",
                            "query", "question", "prompt", "input", "instruction"]
    static let variantKeys = ["site_name", "model_name", "model", "site", "system", "engine", "provider", "source", "name"]
    static let answerKeys = ["response_md", "response", "answer", "output", "completion", "reply", "response_text",
                             "text", "content", "result"]
    static let titleKeys = ["query", "question", "prompt", "input", "instruction", "title"]

    var title: String { "对比 · \(groups.count) 题 × \(variants.count) 个来源" }

    static func detect(in root: JSONNode) -> JSONComparison? {
        switch root.value {
        case .array(let items):
            return detect(records: items)
        case .object(let members):
            for member in members {
                if case .array(let items) = member.value.value, let found = detect(records: items, source: member.key) {
                    return found
                }
            }
            return nil
        default:
            return nil
        }
    }

    static func detect(records: [JSONNode], source: String? = nil) -> JSONComparison? {
        let objects: [(members: [JSONMember], start: Int)] = records.compactMap {
            if case .object(let members) = $0.value { (members, $0.start) } else { nil }
        }
        guard objects.count >= 2, objects.count * 5 >= records.count * 4 else { return nil }

        func text(_ members: [JSONMember], _ key: String) -> String? {
            guard let member = members.first(where: { $0.key.lowercased() == key }) else { return nil }
            switch member.value.value {
            case .string(let value): return value.trimmingCharacters(in: .whitespacesAndNewlines)
            case .number(let raw): return raw
            default: return nil
            }
        }
        func coverage(_ key: String) -> Bool {
            objects.filter { text($0.members, key).map { !$0.isEmpty } ?? false }.count * 5 >= objects.count * 4
        }

        guard let answerKey = answerKeys.first(where: { key in
            objects.filter { text($0.members, key) != nil }.count * 2 >= objects.count
        }) else { return nil }

        for groupKey in groupKeys where coverage(groupKey) {
            var order: [String] = []
            var buckets: [String: [(members: [JSONMember], start: Int)]] = [:]
            for object in objects {
                guard let value = text(object.members, groupKey), !value.isEmpty else { continue }
                if buckets[value] == nil { order.append(value) }
                buckets[value, default: []].append(object)
            }
            guard buckets.values.contains(where: { $0.count >= 2 }), order.count < objects.count else { continue }

            for variantKey in variantKeys where variantKey != groupKey && coverage(variantKey) {
                let distinctInGroups = buckets.values.allSatisfy { bucket in
                    let names = bucket.compactMap { text($0.members, variantKey) }
                    return Set(names).count == names.count
                }
                var variants: [String] = []
                for object in objects {
                    if let name = text(object.members, variantKey), !name.isEmpty, !variants.contains(name) { variants.append(name) }
                }
                guard distinctInGroups, variants.count >= 2, variants.count <= 8 else { continue }

                let groups = order.prefix(200).map { value -> Group in
                    let bucket = buckets[value] ?? []
                    let title = titleKeys.lazy.compactMap { key in bucket.lazy.compactMap { text($0.members, key) }.first { !$0.isEmpty } }.first ?? value
                    let entries = bucket.map { Entry(variant: text($0.members, variantKey) ?? "未命名", members: $0.members, start: $0.start) }
                        .sorted { (variants.firstIndex(of: $0.variant) ?? 0) < (variants.firstIndex(of: $1.variant) ?? 0) }
                    return Group(title: title.replacingOccurrences(of: "\n", with: " "), start: bucket.first?.start ?? 0, entries: entries)
                }
                return JSONComparison(source: source, groupKey: groupKey, variantKey: variantKey, answerKey: answerKey,
                                      variants: variants, groups: groups)
            }
        }
        return nil
    }

    func html(expandAll: Bool) -> String {
        let builder = JSONRenderer.Builder(expandAll: expandAll)
        let origin = source.map { "<code>\(MarkdownRenderer.escape($0))</code> 中" } ?? ""
        var output = """
        <section class="jcompare" id="section-\(Self.headerAnchor)">\
        <h2 class="jsection">\(MarkdownRenderer.escape(title))</h2>\
        <p class="jcmp-note">按 <code>\(MarkdownRenderer.escape(groupKey))</code> 分组 \(origin)的记录，\
        每列是一个 <code>\(MarkdownRenderer.escape(variantKey))</code>，正文取 <code>\(MarkdownRenderer.escape(answerKey))</code>。</p>
        """
        for (index, group) in groups.enumerated() {
            output += "<div class=\"jcmp-group\" id=\"section-\(Self.groupAnchor(index))\">"
            output += "<div class=\"jcmp-q\"><span class=\"jcmp-no\">\(index + 1)</span>\(MarkdownRenderer.escape(group.title))</div>"
            output += "<div class=\"jcmp-cols\">"
            for entry in group.entries {
                output += "<div class=\"jcmp-col\"><div class=\"jcmp-head\"><span class=\"jcmp-name\">\(MarkdownRenderer.escape(entry.variant))</span>"
                output += meta(entry.members) + "</div>"
                if let problem = problem(entry.members) {
                    output += "<div class=\"jcmp-error\">\(MarkdownRenderer.escape(problem))</div>"
                }
                // Prefer the dominant answer field; records that store it elsewhere fall back to the next candidate.
                let keys = [answerKey] + Self.answerKeys.filter { $0 != answerKey }
                let answer = keys.lazy.compactMap { key in
                    entry.members.first { $0.key.lowercased() == key }.flatMap { member -> String? in
                        if case .string(let value) = member.value.value,
                           !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return value }
                        return nil
                    }
                }.first
                output += answer.map { "<div class=\"jcmp-body\">\(builder.answer($0))</div>" }
                    ?? "<div class=\"jcmp-body jcmp-none\">无回答</div>"
                output += "</div>"
            }
            output += "</div></div>"
        }
        return output + "</section>"
    }

    /// Durations and token counts, the numbers people compare across sources.
    private func meta(_ members: [JSONMember]) -> String {
        var items: [String] = []
        for member in members {
            guard case .number(let raw) = member.value.value else { continue }
            let key = member.key.lowercased()
            if key.hasSuffix("ms") || key.hasSuffix("millis") || key.hasSuffix("latency") {
                items.append("\(member.key) " + (JSONRenderer.numberHint(key: key, raw: raw) ?? "\(raw) 毫秒"))
            } else if key.contains("token") || key == "score" || key == "rating" {
                items.append("\(member.key) \(raw)")
            }
        }
        guard !items.isEmpty else { return "" }
        return "<span class=\"jcmp-meta\">" + items.prefix(4).map { MarkdownRenderer.escape($0) }.joined(separator: " · ") + "</span>"
    }

    private func problem(_ members: [JSONMember]) -> String? {
        for key in ["error", "err", "exception"] {
            if let member = members.first(where: { $0.key.lowercased() == key }) {
                switch member.value.value {
                case .string(let value) where !value.isEmpty: return "\(member.key)：\(value)"
                case .object(let inner) where !inner.isEmpty: return "\(member.key)：" + JSONFormatter.serialize(member.value, indent: nil)
                default: break
                }
            }
        }
        if let status = members.first(where: { $0.key.lowercased() == "status" }), case .string(let value) = status.value.value,
           !["ok", "success", "succeeded", "done", "completed", "200", ""].contains(value.lowercased()) {
            return "status：\(value)"
        }
        return nil
    }
}
