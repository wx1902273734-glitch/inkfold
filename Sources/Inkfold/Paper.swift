import AppKit
import SwiftUI

/// Page background. Each paper carries its own ink so contrast stays above 4.5:1.
enum Paper: String, CaseIterable, Identifiable, Sendable {
    case white, ivory, xuan, lightKraft, kraft, green, ink, night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: "纯白"
        case .ivory: "米白"
        case .xuan: "宣纸"
        case .lightKraft: "浅牛皮纸"
        case .kraft: "牛皮纸"
        case .green: "豆沙绿"
        case .ink: "墨夜"
        case .night: "暖夜"
        }
    }

    var isDark: Bool { self == .ink || self == .night }
    var hasTexture: Bool { self == .xuan || self == .kraft || self == .night }

    private var palette: (background: String, foreground: String, secondary: String, rule: String,
                          accent: String, code: String, codeInk: String, selection: String) {
        switch self {
        case .white: ("#FFFFFF", "#1F201E", "#666A64", "#E2E3DF", "#315C8C", "#F1F2EE", "#9A4A20", "#D5E9E3")
        case .ivory: ("#FAF6EC", "#26231D", "#6E675A", "#E6DFCF", "#3B5F86", "#F0EADB", "#9A4A20", "#DCE5D3")
        case .xuan: ("#F4EDDF", "#29251D", "#6C6455", "#E2D8C4", "#8A3E2E", "#ECE3D1", "#8A3E2E", "#E4DCC0")
        case .lightKraft: ("#EFE2C8", "#2E261A", "#6C5F45", "#DACAA8", "#8A5A2B", "#E5D5B4", "#7E4A1E", "#DCD4AE")
        case .kraft: ("#D9C39C", "#2A2115", "#56462E", "#C2A97E", "#6E4316", "#CCB289", "#6E4316", "#C6BD8C")
        case .green: ("#E2EBD8", "#1F2A1E", "#566454", "#C9D6BD", "#2F6B55", "#D4DFC9", "#7E4A1E", "#C4DBC8")
        case .ink: ("#1C1E1B", "#E3E5DF", "#A2A79E", "#3A3E38", "#86B6E8", "#262924", "#D79A6E", "#2F5148")
        case .night: ("#27221C", "#EAE0CD", "#ADA18B", "#423A2E", "#D9A86A", "#322B22", "#E0A46E", "#4B4231")
        }
    }

    var background: String { palette.background }
    var foreground: String { palette.foreground }
    var secondary: String { palette.secondary }
    var rule: String { palette.rule }
    var accent: String { palette.accent }
    var codeBackground: String { palette.code }
    var codeInk: String { palette.codeInk }
    var selection: String { palette.selection }

    /// Sidebar and status bar sit on the same sheet, shaded 4% in sRGB so the hue stays put.
    var shade: Color { isDark ? .white.opacity(0.04) : .black.opacity(0.04) }

    static func color(_ hex: String) -> NSColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// Migrates the old dark-workbench switch when no paper has been chosen yet.
    static func stored(_ raw: String, legacyDark: Bool) -> Paper {
        Paper(rawValue: raw) ?? (legacyDark ? .ink : .ivory)
    }
}

/// Procedural paper grain: tileable mottling plus short fibres, drawn once per paper.
enum PaperTexture {
    static let points: CGFloat = 160
    private static let pixels = 320

    private static let images: [Paper: CGImage] = Dictionary(uniqueKeysWithValues:
        Paper.allCases.filter(\.hasTexture).compactMap { paper in make(paper).map { (paper, $0) } })
    private static let dataURLs: [Paper: String] = images.compactMapValues { image in
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            .map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    static func image(_ paper: Paper) -> CGImage? { images[paper] }
    static func dataURL(_ paper: Paper) -> String? { dataURLs[paper] }

    private static func make(_ paper: Paper) -> CGImage? {
        let (ink, blotch, grain, fibre, light): ((Double, Double, Double), Double, Double, Double, Bool) = switch paper {
        case .xuan: ((150, 125, 80), 0.035, 0.045, 0.12, false)
        case .kraft: ((95, 62, 25), 0.045, 0.06, 0.16, false)
        default: ((255, 235, 200), 0.02, 0.03, 0.06, true)
        }
        let size = pixels
        var seed: UInt64 = 0x9E3779B97F4A7C15 &+ UInt64(paper.rawValue.utf8.count)
        func random() -> Double {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Double(seed % 10_000) / 10_000
        }
        // Tileable value noise on a 16×16 lattice for soft mottling.
        let cells = 16
        let lattice = (0..<cells * cells).map { _ in random() }
        func noise(_ x: Double, _ y: Double) -> Double {
            let fx = x * Double(cells), fy = y * Double(cells)
            let x0 = Int(fx) % cells, y0 = Int(fy) % cells
            let x1 = (x0 + 1) % cells, y1 = (y0 + 1) % cells
            let tx = fx - fx.rounded(.down), ty = fy - fy.rounded(.down)
            let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
            let top = lattice[y0 * cells + x0] * (1 - sx) + lattice[y0 * cells + x1] * sx
            let bottom = lattice[y1 * cells + x0] * (1 - sx) + lattice[y1 * cells + x1] * sx
            return top * (1 - sy) + bottom * sy
        }
        var buffer = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let mottle = noise(Double(x) / Double(size), Double(y) / Double(size))
                let alpha = min(1, mottle * blotch + random() * grain)
                let a = (alpha * 255 / 4).rounded() * 4 / 255
                let index = (y * size + x) * 4
                buffer[index] = UInt8(ink.0 * a); buffer[index + 1] = UInt8(ink.1 * a)
                buffer[index + 2] = UInt8(ink.2 * a); buffer[index + 3] = UInt8(a * 255)
            }
        }
        guard let context = CGContext(data: &buffer, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setLineCap(.round)
        let fibreColor = light ? CGColor(srgbRed: 1, green: 0.92, blue: 0.78, alpha: 1)
            : CGColor(srgbRed: ink.0 / 255, green: ink.1 / 255, blue: ink.2 / 255, alpha: 1)
        for _ in 0..<170 {
            let start = CGPoint(x: random() * Double(size), y: random() * Double(size))
            let length = 10 + random() * 46
            let angle = (random() - 0.5) * 0.35
            let end = CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
            context.setStrokeColor(fibreColor.copy(alpha: fibre * (0.35 + random() * 0.65))!)
            context.setLineWidth(0.6 + random() * 0.9)
            for dx in [-1.0, 0, 1] { for dy in [-1.0, 0, 1] {
                let offset = CGPoint(x: dx * Double(size), y: dy * Double(size))
                context.move(to: CGPoint(x: start.x + offset.x, y: start.y + offset.y))
                context.addLine(to: CGPoint(x: end.x + offset.x, y: end.y + offset.y))
                context.strokePath()
            } }
        }
        return context.makeImage()
    }
}

/// Window-wide sheet behind the editor, outline and status bar.
struct PaperBackground: View {
    let paper: Paper
    let texture: Bool

    var body: some View {
        ZStack {
            Color(nsColor: Paper.color(paper.background))
            if texture, let image = PaperTexture.image(paper) {
                Image(nsImage: NSImage(cgImage: image, size: NSSize(width: PaperTexture.points, height: PaperTexture.points)))
                    .resizable(resizingMode: .tile)
            }
        }
    }
}

/// In full screen macOS moves the toolbar into its own window and paints a plain system background
/// behind the items, so the paper stops below the toolbar. Lay a paper sheet over that background,
/// under the toolbar items. The window can rebuild its titlebar, so the sheet is re-checked on update.
struct FullScreenToolbarPaper: NSViewRepresentable {
    let paper: Paper
    let texture: Bool

    func makeNSView(context: Context) -> PainterView { PainterView() }

    func updateNSView(_ view: PainterView, context: Context) {
        view.fill = texture ? paperPattern : Paper.color(paper.background)
    }

    private var paperPattern: NSColor {
        guard let grain = PaperTexture.image(paper) else { return Paper.color(paper.background) }
        let tile = NSImage(size: NSSize(width: PaperTexture.points, height: PaperTexture.points), flipped: false) { rect in
            Paper.color(paper.background).setFill()
            rect.fill()
            NSGraphicsContext.current?.cgContext.draw(grain, in: rect)
            return true
        }
        return NSColor(patternImage: tile)
    }

    final class PainterView: NSView {
        var fill: NSColor? { didSet { paint() } }
        private var token: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            token.map(NotificationCenter.default.removeObserver)
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.paint() }
            }
        }

        private func paint() {
            guard let window, window.styleMask.contains(.fullScreen), let fill else { return }
            for toolbar in NSApp.windows where String(describing: type(of: toolbar)) == "NSToolbarFullScreenWindow"
                && toolbar.screen == window.screen && abs(toolbar.frame.width - window.frame.width) < 1 {
                guard let root = toolbar.contentView, let background = Self.find("NSTitlebarBackgroundView", in: root),
                      let container = background.superview else { continue }
                if let sheet = container.subviews.first(where: { $0 is SheetView }) as? SheetView {
                    if sheet.fill != fill { sheet.fill = fill }
                } else {
                    let sheet = SheetView(frame: container.bounds)
                    sheet.autoresizingMask = [.width, .height]
                    sheet.fill = fill
                    container.addSubview(sheet, positioned: .above, relativeTo: background)
                }
            }
        }

        private static func find(_ name: String, in view: NSView) -> NSView? {
            if String(describing: type(of: view)) == name { return view }
            for child in view.subviews { if let match = find(name, in: child) { return match } }
            return nil
        }
    }

    final class SheetView: NSView {
        var fill: NSColor = .clear { didSet { needsDisplay = true } }
        override func draw(_ dirtyRect: NSRect) {
            fill.setFill()
            dirtyRect.fill()
        }
    }
}

