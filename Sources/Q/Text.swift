import Foundation

// Numbers and times as text.

/// Wrapped so that the sign stays after the number inside an Arabic sentence, as `speed` does for its unit.
func percent(_ v: Double) -> String { "\u{2066}\(Int((min(1, max(0, v)) * 100 + 1e-6).rounded(.down)))%\u{2069}" }
func gigabytes(_ b: UInt64) -> String { String(format: "%.0f", Double(b) / 1_073_741_824) }
func bytes(_ b: Int64) -> String { b >= 1_000_000_000 ? String(format: "%.2f GB", Double(b) / 1e9) : String(format: "%.0f MB", Double(b) / 1e6) }
func speed(_ v: Double) -> String {
    let s = v >= 1e6 ? String(format: "%.1f MB/s", v / 1e6) : String(format: "%.0f KB/s", v / 1e3)
    return "\u{2066}\(s)\u{2069}"        // keeps the unit after the number in Arabic text
}
func shortSpeed(_ v: Double) -> String { v >= 9.95e6 ? String(format: "%.0f MB/s", v / 1e6) : v >= 1e6 ? String(format: "%.1f MB/s", v / 1e6) : String(format: "%.0f KB/s", v / 1e3) }
/// For beside the notch, where there is room for four characters.
func tinySpeed(_ v: Double) -> String { v >= 9.95e6 ? String(format: "%.0fM", v / 1e6) : v >= 1e6 ? String(format: "%.1fM", v / 1e6) : String(format: "%.0fK", v / 1e3) }
func linkSpeed(_ b: Double) -> String { b >= 1e9 ? String(format: "%g Gb/s", (b / 1e8).rounded() / 10) : String(format: "%.0f Mb/s", b / 1e6) }
func clock(_ t: TimeInterval) -> String {
    let s = Int(max(0, t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
@MainActor func left(_ t: TimeInterval) -> String { tr("\(clock(t)) left", "فاضل \(clock(t))") }
@MainActor func ago(_ d: Date) -> String {
    let m = Int(Date().timeIntervalSince(d) / 60)
    return m < 1 ? tr("just now", "دلوقتي") : m < 60 ? tr("\(m)m ago", "من \(m) د")
        : m < 1440 ? tr("\(m / 60)h ago", "من \(m / 60) س") : tr("\(m / 1440)d ago", "من \(m / 1440) يوم")
}
func size(_ b: Int64) -> String {
    let g = Double(b) / 1e9
    return "\u{2066}" + (g >= 1000 ? String(format: "%.2f TB", g / 1000) : String(format: "%.0f GB", g)) + "\u{2069}"
}
func oneLine(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
