import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var inkfoldMarkdown: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }

    static var inkfoldJSONLines: UTType {
        UTType(importedAs: "org.jsonlines.jsonl", conformingTo: .plainText)
    }
}

struct InkfoldDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.inkfoldMarkdown, .json, .inkfoldJSONLines, .plainText]
    }

    static var writableContentTypes: [UTType] {
        [.inkfoldMarkdown, .json, .inkfoldJSONLines, .plainText]
    }

    var text: String

    init(text: String = InkfoldDocument.welcomeText) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
            return
        }

        if let unicode = String(data: data, encoding: .unicode) {
            text = unicode
            return
        }

        throw CocoaError(.fileReadInapplicableStringEncoding)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard let data = text.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return FileWrapper(regularFileWithContents: data)
    }

    static let welcomeText = """
    # 欢迎使用 Inkfold

    Inkfold 把 Markdown 源码、文档结构和最终阅读效果放在同一张工作台上。

    ## 从这里开始

    - 在编辑器中输入 Markdown
    - 用工具栏切换编辑、分屏和阅读
    - 在宽度菜单里选择阅读、宽屏或铺满
    - 点击左侧大纲跳转到标题

    > 你的文件始终是普通 Markdown，可以用任何编辑器继续打开。

    ```swift
    let document = "local-first"
    print(document)
    ```

    | 能力 | 状态 |
    | --- | --- |
    | 实时预览 | 已可用 |
    | 宽屏显示 | 已可用 |
    | TextBundle | 规划中 |
    """
}
