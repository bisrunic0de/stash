import Foundation

enum Format {
    // Built once and only read afterwards. `ByteCountFormatter` is the one of the
    // three Foundation does not mark Sendable, so it says so out loud.
    nonisolated(unsafe) private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    static func size(_ bytes: Int64) -> String {
        byteFormatter.string(fromByteCount: bytes)
    }

    static func date(_ date: Date?) -> String {
        date.map { dateFormatter.string(from: $0) } ?? "—"
    }

    /// Turkish writes %42, English writes 42%. The formatter knows which; a format
    /// string with the sign hard-coded on one side does not.
    private static let percentFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    /// Compression ratio as a percentage saved, or `nil` when it cannot be computed.
    static func ratio(original: Int64, compressed: Int64) -> String? {
        guard original > 0, compressed > 0 else { return nil }
        let saved = 1 - (Double(compressed) / Double(original))
        return percentFormatter.string(from: NSNumber(value: max(0, saved)))
    }
}
