import Foundation

/// libarchive status codes. Declared here rather than imported because they are
/// preprocessor macros, which Swift surfaces inconsistently across SDK versions.
enum ArchiveStatus {
    static let ok: Int32 = 0
    static let eof: Int32 = 1
    static let retry: Int32 = -10
    static let warn: Int32 = -20
    static let failed: Int32 = -25
    static let fatal: Int32 = -30
}

/// Progress reported during a long read or write.
struct ArchiveProgress {
    var currentPath: String
    var completedUnits: Int64
    var totalUnits: Int64

    var fraction: Double {
        totalUnits > 0 ? min(1, Double(completedUnits) / Double(totalUnits)) : 0
    }
}

/// What to do about an entry whose target file already exists on disk.
///
/// Extraction used to overwrite unconditionally, which silently destroyed files
/// the archive happened to share a name with. The decision now belongs to the
/// caller, and the default — when no handler is supplied — is the one that can
/// never lose data.
enum ConflictResolution: Sendable {
    /// Replace the file that is already there.
    case overwrite
    /// Leave the existing file alone and skip this entry.
    case skip
    /// Write alongside it as `name 2.ext`.
    case keepBoth
}

/// A cancellation token shared between the UI and a background operation.
final class ArchiveCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
    }
}

/// Reads archives through libarchive: listing contents and extracting entries.
///
/// Every method opens its own handle. libarchive streams strictly forward, so
/// extracting a subset still walks the whole archive — it just skips the data of
/// entries we do not want, which is far cheaper than decompressing them.
enum ArchiveReader {

    // MARK: - Listing

    /// Walks the archive once and returns every entry's metadata.
    ///
    /// - Parameter password: supplied to libarchive up front; harmless when the
    ///   archive turns out not to be encrypted.
    static func list(url: URL, password: String? = nil) throws -> ArchiveListing {
        let handle = try openForReading(url: url, password: password)
        defer { archive_read_free(handle) }

        var entries: [ArchiveEntryInfo] = []
        var sawEncryptedEntry = false
        var entry: OpaquePointer?

        while true {
            let status = archive_read_next_header(handle, &entry)
            if status == ArchiveStatus.eof { break }

            if status < ArchiveStatus.warn {
                throw mapFailure(handle: handle, password: password)
            }
            guard let entry else { break }

            let info = makeEntryInfo(entry)
            if info.isEncrypted { sawEncryptedEntry = true }
            entries.append(info)
        }

        // A format that encrypts its header (7z -mhe, RAR5 -hp) reports this even
        // when individual entries do not carry the flag.
        let headerEncrypted = archive_read_has_encrypted_entries(handle) > 0

        return ArchiveListing(url: url,
                              formatName: string(archive_format_name(handle)) ?? String(localized: "bilinmeyen"),
                              filterNames: filterNames(handle),
                              entries: entries,
                              isEncrypted: sawEncryptedEntry || headerEncrypted)
    }

    // MARK: - Extraction

    /// Extracts entries into `destination`.
    ///
    /// - Parameter paths: entry paths to extract, or `nil` for the whole archive.
    ///   Directory prefixes are honoured, so passing `docs` extracts `docs/**`.
    /// - Parameter onConflict: consulted for every entry whose target already
    ///   exists. Omitting it means `.keepBoth`: nothing on disk is ever replaced
    ///   unless a caller explicitly asks for it.
    @discardableResult
    static func extract(url: URL,
                        paths: Set<String>? = nil,
                        to destination: URL,
                        password: String? = nil,
                        onConflict: (@Sendable (URL) -> ConflictResolution)? = nil,
                        cancellation: ArchiveCancellation? = nil,
                        progress: ((ArchiveProgress) -> Void)? = nil) throws -> Int {

        // An empty set is not "extract nothing", it is a caller that lost track of
        // its selection. Reporting success for it hides the mistake from the user.
        if let paths, paths.isEmpty { throw ArchiveError.emptySelection }

        let totalBytes = fileSize(of: url)
        let handle = try openForReading(url: url, password: password)
        defer { archive_read_free(handle) }

        let writer = archive_write_disk_new()
        defer { archive_write_free(writer) }

        // SECURE_NODOTDOT and SECURE_SYMLINKS are libarchive's own defence against
        // the path-traversal class of bug (the WinRAR CVE-2018-20250 pattern). We
        // additionally validate each path ourselves before handing it over.
        let options = ARCHIVE_EXTRACT_TIME
            | ARCHIVE_EXTRACT_PERM
            | ARCHIVE_EXTRACT_ACL
            | ARCHIVE_EXTRACT_FFLAGS
            | ARCHIVE_EXTRACT_SECURE_NODOTDOT
            | ARCHIVE_EXTRACT_SECURE_SYMLINKS
        archive_write_disk_set_options(writer, Int32(options))
        archive_write_disk_set_standard_lookup(writer)

        // SECURE_SYMLINKS refuses to write through *any* symlinked path component,
        // including ones in the destination the user picked themselves — /tmp and
        // /var are symlinks on macOS. Canonicalising the root first keeps the
        // protection where it matters (components the archive itself creates)
        // without rejecting a perfectly ordinary destination folder.
        try FileManager.default.createDirectory(at: destination,
                                                withIntermediateDirectories: true)
        let destinationRoot = destination.canonicalFileURL

        var extractedCount = 0
        var entry: OpaquePointer?

        while true {
            if cancellation?.isCancelled == true { throw ArchiveError.cancelled }

            let status = archive_read_next_header(handle, &entry)
            if status == ArchiveStatus.eof { break }
            if status < ArchiveStatus.warn { throw mapFailure(handle: handle, password: password) }
            guard let entry else { break }

            let info = makeEntryInfo(entry)
            if let paths, !matches(path: info.path, selection: paths) { continue }

            var target = try safeDestination(for: info.path, under: destinationRoot)

            // Directories are merged, not replaced — an existing folder of the same
            // name is where the archive's own files are meant to land.
            if !info.isDirectory, FileManager.default.fileExists(atPath: target.path) {
                switch onConflict?(target) ?? .keepBoth {
                case .overwrite:
                    break
                case .skip:
                    // libarchive skips the unread data when the next header is read,
                    // so leaving the loop early keeps the stream in step.
                    continue
                case .keepBoth:
                    target = target.nonConflictingURL
                }
            }

            target.path.withCString { archive_entry_set_pathname(entry, $0) }

            progress?(ArchiveProgress(currentPath: info.path,
                                      completedUnits: bytesRead(handle),
                                      totalUnits: totalBytes))

            let headerStatus = archive_write_header(writer, entry)
            if headerStatus < ArchiveStatus.warn {
                throw ArchiveError.writeFailed(ArchiveError.message(writer))
            }

            if !info.isDirectory {
                try copyData(from: handle,
                             to: writer,
                             password: password,
                             cancellation: cancellation,
                             path: info.path,
                             total: totalBytes,
                             progress: progress)
            }

            if archive_write_finish_entry(writer) < ArchiveStatus.warn {
                throw ArchiveError.writeFailed(ArchiveError.message(writer))
            }
            extractedCount += 1
        }

        progress?(ArchiveProgress(currentPath: "", completedUnits: totalBytes, totalUnits: totalBytes))
        return extractedCount
    }

    /// Verifies an archive by decompressing every entry and discarding the output.
    static func test(url: URL,
                     password: String? = nil,
                     cancellation: ArchiveCancellation? = nil,
                     progress: ((ArchiveProgress) -> Void)? = nil) throws {
        let totalBytes = fileSize(of: url)
        let handle = try openForReading(url: url, password: password)
        defer { archive_read_free(handle) }

        var entry: OpaquePointer?
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)

        while true {
            if cancellation?.isCancelled == true { throw ArchiveError.cancelled }

            let status = archive_read_next_header(handle, &entry)
            if status == ArchiveStatus.eof { break }
            if status < ArchiveStatus.warn { throw mapFailure(handle: handle, password: password) }
            guard let entry else { break }

            let info = makeEntryInfo(entry)
            progress?(ArchiveProgress(currentPath: info.path,
                                      completedUnits: bytesRead(handle),
                                      totalUnits: totalBytes))

            while true {
                let read = buffer.withUnsafeMutableBytes {
                    archive_read_data(handle, $0.baseAddress, $0.count)
                }
                if read == 0 { break }
                if read < 0 { throw mapFailure(handle: handle, password: password) }
            }
        }
    }

    // MARK: - Handle setup

    private static func openForReading(url: URL, password: String?) throws -> OpaquePointer {
        _ = ArchiveEnvironment.prepare

        guard let handle = archive_read_new() else {
            throw ArchiveError.openFailed(String(localized: "libarchive başlatılamadı"))
        }

        archive_read_support_filter_all(handle)
        archive_read_support_format_all(handle)
        // Bid last for single-stream files like a bare `notes.gz`; the format
        // bidding system only falls back to raw when nothing else matches.
        archive_read_support_format_raw(handle)

        if let password, !password.isEmpty {
            password.withCString { _ = archive_read_add_passphrase(handle, $0) }
        }

        let status = url.path.withCString {
            archive_read_open_filename(handle, $0, 1024 * 64)
        }
        if status != ArchiveStatus.ok {
            let message = ArchiveError.message(handle)
            archive_read_free(handle)
            throw ArchiveError.openFailed(message)
        }
        return handle
    }

    // MARK: - Data copying

    private static func copyData(from reader: OpaquePointer,
                                 to writer: OpaquePointer?,
                                 password: String?,
                                 cancellation: ArchiveCancellation?,
                                 path: String,
                                 total: Int64,
                                 progress: ((ArchiveProgress) -> Void)?) throws {
        var buffer: UnsafeRawPointer?
        var size = 0
        var offset: Int64 = 0

        while true {
            if cancellation?.isCancelled == true { throw ArchiveError.cancelled }

            let status = archive_read_data_block(reader, &buffer, &size, &offset)
            if status == ArchiveStatus.eof { return }
            if status < ArchiveStatus.warn { throw mapFailure(handle: reader, password: password) }

            if archive_write_data_block(writer, buffer, size, offset) < ArchiveStatus.warn {
                throw ArchiveError.writeFailed(ArchiveError.message(writer))
            }

            progress?(ArchiveProgress(currentPath: path,
                                      completedUnits: bytesRead(reader),
                                      totalUnits: total))
        }
    }

    // MARK: - Helpers

    private static func makeEntryInfo(_ entry: OpaquePointer) -> ArchiveEntryInfo {
        let rawPath = string(archive_entry_pathname_utf8(entry))
            ?? string(archive_entry_pathname(entry))
            ?? String(localized: "(adsız)")

        let fileType = archive_entry_filetype(entry)
        let isDirectory = (fileType & S_IFMT) == S_IFDIR || rawPath.hasSuffix("/")

        var modificationDate: Date?
        if archive_entry_mtime_is_set(entry) != 0 {
            modificationDate = Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(entry)))
        }

        return ArchiveEntryInfo(
            path: rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath,
            isDirectory: isDirectory,
            isSymlink: (fileType & S_IFMT) == S_IFLNK,
            size: archive_entry_size_is_set(entry) != 0 ? archive_entry_size(entry) : 0,
            modificationDate: modificationDate,
            isEncrypted: archive_entry_is_encrypted(entry) != 0
        )
    }

    /// True when `path` is one of the selected entries or lives inside a selected folder.
    ///
    /// Walks the path's own ancestors and looks each one up, rather than scanning
    /// the selection for a prefix. The cost is the depth of one path instead of
    /// the size of the selection, which matters when a few thousand selected rows
    /// meet a few hundred thousand entries.
    static func matches(path: String, selection: Set<String>) -> Bool {
        if selection.contains(path) { return true }
        var index = path.startIndex
        while let slash = path[index...].firstIndex(of: "/") {
            if selection.contains(String(path[path.startIndex..<slash])) { return true }
            index = path.index(after: slash)
        }
        return false
    }

    /// Resolves an entry path against the destination, refusing anything that escapes it.
    private static func safeDestination(for entryPath: String, under root: URL) throws -> URL {
        let components = entryPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        guard !components.isEmpty, !components.contains("..") else {
            throw ArchiveError.unsafeEntryPath(entryPath)
        }

        let target = components.reduce(root) { $0.appendingPathComponent($1) }

        // Deliberately *not* `standardizedFileURL`: it rewrites `/private/tmp/x`
        // to `/tmp/x` whenever that path already exists, so a canonical root and a
        // standardised child stop sharing a prefix and this guard rejects a
        // perfectly ordinary extraction — re-extracting into the same folder under
        // /tmp, /var or /etc. The components above are already free of `..` and
        // empty segments, so plain concatenation cannot escape the root.
        guard target.path == root.path || target.path.hasPrefix(root.path + "/") else {
            throw ArchiveError.unsafeEntryPath(entryPath)
        }
        return target
    }

    /// How far through the archive file libarchive has read.
    ///
    /// This costs nothing — libarchive already counts the bytes it pulls off disk.
    /// Progress used to be measured against the total uncompressed size of the
    /// selected entries, which meant listing the archive first: a second full pass
    /// before every extraction. On a solid 7z or RAR, "skipping" an entry still
    /// means decompressing it, so that pass doubled the work. Counting input bytes
    /// is also more honest for a partial extraction, where the whole archive has
    /// to be streamed no matter how little of it is wanted.
    static func bytesRead(_ handle: OpaquePointer) -> Int64 {
        // Index -1 is the filter closest to the file, so this is compressed bytes.
        archive_filter_bytes(handle, -1)
    }

    private static func fileSize(of url: URL) -> Int64 {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return 0
        }
        return Int64(size)
    }

    private static func filterNames(_ handle: OpaquePointer) -> [String] {
        let count = archive_filter_count(handle)
        return (0..<count).compactMap { index -> String? in
            guard let name = string(archive_filter_name(handle, index)) else { return nil }
            return name == "none" ? nil : name
        }
    }

    /// Turns a libarchive failure into a typed error, singling out password problems.
    ///
    /// The structural signal comes first: libarchive knows whether the archive it is
    /// reading holds encrypted entries, and a failure on such an archive is a
    /// password failure whatever the message says. Matching the message alone —
    /// which is what this did — meant 7-Zip's "Damaged 7-Zip archive" for a wrong
    /// passphrase was reported to the user as a corrupt file, and it would have
    /// broken outright the day libarchive shipped translated messages.
    private static func mapFailure(handle: OpaquePointer, password: String?) -> ArchiveError {
        // Positive means "yes, encrypted entries"; 0 none, negative unknown.
        let hasEncryptedEntries = archive_read_has_encrypted_entries(handle) > 0

        let message = ArchiveError.message(handle).lowercased()
        let mentionsCrypto = message.contains("passphrase")
            || message.contains("password")
            || message.contains("encrypted")
            || message.contains("decrypt")

        guard hasEncryptedEntries || mentionsCrypto else {
            return .readFailed(ArchiveError.message(handle))
        }
        if password?.isEmpty ?? true { return .passwordRequired }
        // The message naming the passphrase is the only certain signal; without it
        // an encrypted archive that fails to read could equally be damaged.
        return mentionsCrypto ? .wrongPassword : .wrongPasswordOrDamaged
    }

    private static func string(_ pointer: UnsafePointer<CChar>?) -> String? {
        pointer.map { String(cString: $0) }
    }
}
