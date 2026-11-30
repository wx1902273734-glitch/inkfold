import Foundation

enum DocumentZoom {
    static let minimum = 0.5
    static let maximum = 2.0
    static let step = 0.1
    static let presets = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0]

    static func clamp(_ value: Double) -> Double {
        min(maximum, max(minimum, value))
    }

    static func adjusted(_ value: Double, steps: Int) -> Double {
        let result = (clamp(value) + Double(steps) * step) * 10
        return clamp(result.rounded() / 10)
    }

    static func percentage(_ value: Double) -> Int {
        Int((clamp(value) * 100).rounded())
    }
}
