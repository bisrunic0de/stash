import Foundation

/// One entry as libarchive reported it, flattened.
struct ArchiveEntryInfo: Hashable, Identifiable {
    var id: String { path }

    /// Full path inside the archive, e.g. `docs/img/logo.png`.
    var path: String
    var isDirectory: Bool
    var isSymlink: Bool
    var size: Int64
    var modificationDate: Date?
    var isEncrypted: Bool

    var name: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }
}

/// Everything one pass over an archive tells us.
struct ArchiveListing {
    var url: URL
    /// libarchive's name for the container format, e.g. "ZIP 2.0 (deflation)".
    var formatName: String
    /// Names of the decompression filters applied, outermost last (`gzip`, `xz`…).
    var filterNames: [String]
    var entries: [ArchiveEntryInfo]
    /// True when at least one entry — or the header itself — is encrypted.
    var isEncrypted: Bool

    var totalUncompressedSize: Int64 {
        entries.reduce(0) { $0 + $1.size }
    }

    var fileCount: Int {
        entries.filter { !$0.isDirectory }.count
    }
}
