import Foundation

enum Format {
    private static let byteFormatter: ByteCountFormatter = {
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

    /// Compression ratio as a percentage saved, or `nil` when it cannot be computed.
    static func ratio(original: Int64, compressed: Int64) -> String? {
        guard original > 0, compressed > 0 else { return nil }
        let saved = 1 - (Double(compressed) / Double(original))
        guard saved > 0 else { return "0%" }
        return String(format: "%%%.0f", saved * 100)
    }
}
