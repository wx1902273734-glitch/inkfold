import AppKit
import Foundation

enum PreviewFont: String, CaseIterable, Identifiable {
    case serif
    case system
    case songti
    case kaiti
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .serif: "文稿衬线"
        case .system: "系统黑体"
        case .songti: "宋体"
        case .kaiti: "楷体"
        case .mono: "等宽字体"
        }
    }

    var cssFamily: String {
        switch self {
        case .serif: #""New York", "Songti SC", STSong, Georgia, serif"#
        case .system: #"-apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif"#
        case .songti: #""Songti SC", STSong, serif"#
        case .kaiti: #""Kaiti SC", STKaiti, serif"#
        case .mono: #"ui-monospace, SFMono-Regular, Menlo, "PingFang SC", monospace"#
        }
    }

    var symbol: String {
        switch self {
        case .serif: "textformat"
        case .system: "character"
        case .songti: "character.book.closed"
        case .kaiti: "pencil.line"
        case .mono: "textformat.abc.dottedunderline"
        }
    }
}

enum EditorFont: String, CaseIterable, Identifiable {
    case mono
    case system
    case songti
    case kaiti

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mono: "等宽字体"
        case .system: "系统黑体"
        case .songti: "宋体"
        case .kaiti: "楷体"
        }
    }

    var symbol: String {
        switch self {
        case .mono: "textformat.abc.dottedunderline"
        case .system: "character"
        case .songti: "character.book.closed"
        case .kaiti: "pencil.line"
        }
    }

    func font(size: CGFloat, bold: Bool = false) -> NSFont {
        let base: NSFont
        switch self {
        case .mono:
            base = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .semibold : .regular)
        case .system:
            base = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        case .songti:
            base = NSFont(name: "Songti SC", size: size) ?? NSFont.systemFont(ofSize: size)
        case .kaiti:
            base = NSFont(name: "Kaiti SC", size: size) ?? NSFont.systemFont(ofSize: size)
        }

        guard bold, self == .songti || self == .kaiti else { return base }
        return NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask)
    }
}
