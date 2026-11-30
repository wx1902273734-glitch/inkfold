import CryptoKit
import Foundation

struct TableLayout: Codable, Equatable, Sendable {
    let width: Double
    let columns: [Double]

    init?(width: Double, columns: [Double]) {
        let sum = columns.reduce(0, +)
        guard width.isFinite, (10...4_000).contains(width),
              !columns.isEmpty, columns.allSatisfy({ $0.isFinite && $0 > 0 }),
              sum.isFinite, abs(sum - 100) < 0.1 else { return nil }
        self.width = width
        self.columns = columns
    }

    static func identity(for text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var minimumWidth: Double { 5_600 / (columns.min() ?? 100) }
}

enum TableLayoutPreferences {
    static func load(document: URL?, defaults: UserDefaults = .standard) -> [String: TableLayout] {
        guard let document, let data = defaults.data(forKey: key(for: document)),
              let values = try? JSONDecoder().decode([String: TableLayout].self, from: data) else { return [:] }
        return values.compactMapValues { TableLayout(width: $0.width, columns: $0.columns) }
    }

    static func save(_ layouts: [String: TableLayout], document: URL?, defaults: UserDefaults = .standard) {
        guard let document else { return }
        let key = key(for: document)
        if layouts.isEmpty { defaults.removeObject(forKey: key) }
        else if let data = try? JSONEncoder().encode(layouts) { defaults.set(data, forKey: key) }
    }

    private static func key(for document: URL) -> String {
        "tableLayout." + TableLayout.identity(for: document.standardizedFileURL.path)
    }
}
