import Foundation

enum StatsFormatter {
    static func percentage(_ value: Double) -> String {
        "\(Int(round(value * 100)))%"
    }

    /// RAM in GiB (1024^3). RAM sizes are binary multiples, so dividing by
    /// 1024 and then by 1_000_000 (a mixed unit) was wrong:
    /// 38_654_705_664 bytes must render as 36.00.
    static func memoryGB(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        return String(format: "%.2f", gib)
    }

    static func diskGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        return String(format: "%.1f", gb)
    }

    /// Short whole-number free space for the dot-matrix bar: "92G", "1.2T".
    /// Values that would round to 1000G switch to terabytes instead.
    static func diskFree(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        if gb >= 999.5 {
            return String(format: "%.1fT", gb / 1_000.0)
        }
        return "\(Int(gb.rounded()))G"
    }

    static func networkSpeed(_ bytesPerSec: UInt64) -> String {
        if bytesPerSec == 0 { return "0" }
        if bytesPerSec >= 1_000_000_000 {
            return String(format: "%.1fG", Double(bytesPerSec) / 1_000_000_000.0)
        }
        if bytesPerSec >= 1_000_000 {
            return String(format: "%.1fM", Double(bytesPerSec) / 1_000_000.0)
        }
        return String(format: "%.1fK", Double(bytesPerSec) / 1_000.0)
    }

    static func temperature(_ celsius: Double) -> String {
        if celsius < 0 { return "--" }
        return "\(Int(round(celsius)))°"
    }
}
