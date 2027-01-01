import Foundation

/// Creates and edits archives through libarchive.
///
/// libarchive writes strictly forward, so there is no such thing as modifying an
/// archive in place: `add` and `remove` rebuild the file into a temporary and
/// swap it in atomically. That is the same thing WinRAR does under the hood for
/// solid archives, and it keeps the on-disk file valid if the process dies.
enum ArchiveWriter {

    /// One item queued for compression, with the name it should take inside the archive.
    struct Item {
        var sourceURL: URL
        /// Path inside the archive, e.g. `Photos/beach.jpg`.
        var entryPath: String
        var isDirectory: Bool
    }

    // MARK: - Creating

    /// The single entry a name-hiding archive shows to anyone without the password.
    ///
    /// Deliberately neutral and untranslated: it is the one thing an onlooker can
    /// read, so it must give away nothing — not the contents, not the language of
    /// the person who made it.
    static let hiddenContentsName = "archive.tar.gz"

    /// Compresses `sources` into a new archive at `destination`.
    ///
    /// - Parameter password: only honoured for ZIP, which is the one format
    ///   libarchive can encrypt on write (WinZip AES-256).
    /// - Parameter hidesFileNames: wraps everything in a single inner archive so
    ///   the encrypted result reveals no file names. See `createHidingNames`.
    static func create(sources: [URL],
                       destination: URL,
                       format: ArchiveFormat,
                       level: CompressionLevel = .normal,
                       password: String? = nil,
                       hidesFileNames: Bool = false,
                       cancellation: ArchiveCancellation? = nil,
                       progress: ((ArchiveProgress) -> Void)? = nil) throws {

        if hidesFileNames {
            try createHidingNames(sources: sources,
                                  destination: destination,
                                  format: format,
                                  level: level,
                                  password: password,
                                  cancellation: cancellation,
                                  progress: progress)
            return
        }

        let items = try enumerateItems(from: sources)
        let totalBytes = items.reduce(Int64(0)) { $0 + (fileSize(of: $1.sourceURL) ?? 0) }

        let handle = try openForWriting(destination: destination,
                                        format: format,
                                        level: level,
                                        password: password)
        var closed = false
        defer {
            if !closed { archive_write_close(handle) }
            archive_write_free(handle)
        }

        var written: Int64 = 0
        for item in items {
            if cancellation?.isCancelled == true {
                throw ArchiveError.cancelled
            }
            progress?(ArchiveProgress(currentPath: item.entryPath,
                                      completedUnits: written,
                                      totalUnits: totalBytes))
            written += try write(item: item, to: handle)
        }

        closed = true
        if archive_write_close(handle) < ArchiveStatus.warn {
            throw ArchiveError.writeFailed(ArchiveError.message(handle))
        }
        progress?(ArchiveProgress(currentPath: "", completedUnits: totalBytes, totalUnits: totalBytes))
    }

    /// Builds an encrypted archive that shows no file names.
    ///
    /// AES-256 in ZIP encrypts contents but leaves every name and size readable
    /// without the password — enough to know that "payslip.pdf" is in there. The
    /// format that solves this properly is 7-Zip's encrypted header, which
    /// libarchive cannot write at all. What it *can* do is put everything inside
    /// one inner archive and encrypt that, which hides the names just as well: an
    /// onlooker sees a single opaque entry.
    ///
    /// The cost is real and belongs in the interface, not hidden here: a tar
    /// cannot be browsed or partially extracted without streaming through it, so
    /// the archive Stash is best at — walk in, take one file — is exactly what
    /// this option gives up.
    private static func createHidingNames(sources: [URL],
                                          destination: URL,
                                          format: ArchiveFormat,
                                          level: CompressionLevel,
                                          password: String?,
                                          cancellation: ArchiveCancellation?,
                                          progress: ((ArchiveProgress) -> Void)?) throws {

        guard format.supportsEncryption else {
            throw ArchiveError.encryptionUnsupported(format.displayName)
        }
        // Hiding names without encrypting them protects nothing: anyone could
        // unwrap the inner archive and read the list.
        guard let password, !password.isEmpty else {
            throw ArchiveError.passwordRequired
        }

        let scratch = try ArchiveScratch.makeDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        // Compress once, on the inside. The wrapper only encrypts, so it stores.
        let inner = scratch.appendingPathComponent(hiddenContentsName)
        try create(sources: sources,
                   destination: inner,
                   format: .tarGz,
                   level: level,
                   cancellation: cancellation,
                   progress: progress)

        try create(sources: [inner],
                   destination: destination,
                   format: format,
                   level: .store,
                   password: password,
                   cancellation: cancellation,
                   progress: progress)
    }

    // MARK: - Editing

    /// Adds files to an existing archive by rebuilding it.
    static func add(sources: [URL],
                    to archiveURL: URL,
                    insideDirectory: String = "",
                    password: String? = nil,
                    level: CompressionLevel = .maximum,
                    cancellation: ArchiveCancellation? = nil,
                    progress: ((ArchiveProgress) -> Void)? = nil) throws {

        let newItems = try enumerateItems(from: sources).map { item -> Item in
            var copy = item
            if !insideDirectory.isEmpty {
                copy.entryPath = "\(insideDirectory)/\(item.entryPath)"
            }
            return copy
        }
        let replaced = Set(newItems.map(\.entryPath))

        try rebuild(archiveURL: archiveURL,
                    password: password,
                    level: level,
                    cancellation: cancellation,
                    progress: progress,
                    keeping: { !replaced.contains($0) },
                    appending: newItems)
    }

    /// Removes entries from an archive by rebuilding it without them.
    static func remove(paths: Set<String>,
                       from archiveURL: URL,
                       password: String? = nil,
                       level: CompressionLevel = .maximum,
                       cancellation: ArchiveCancellation? = nil,
                       progress: ((ArchiveProgress) -> Void)? = nil) throws {

        try rebuild(archiveURL: archiveURL,
                    password: password,
                    level: level,
                    cancellation: cancellation,
                    progress: progress,
                    keeping: { !ArchiveReader.matches(path: $0, selection: paths) },
                    appending: [])
    }

    /// Streams an archive into a fresh one, filtering entries and appending new files.
    ///
    /// - Parameter level: how hard to compress the rebuilt archive. No format
    ///   records the level it was written with, so it cannot be recovered — and
    ///   the old fixed `.normal` quietly inflated every archive that had been
    ///   made with `.maximum`. Defaulting to the strongest setting means editing
    ///   an archive can cost time but never costs size, which is the direction a
    ///   user notices.
    private static func rebuild(archiveURL: URL,
                                password: String?,
                                level: CompressionLevel,
                                cancellation: ArchiveCancellation?,
                                progress: ((ArchiveProgress) -> Void)?,
                                keeping shouldKeep: (String) -> Bool,
                                appending items: [Item]) throws {

        guard let format = detectWritableFormat(for: archiveURL) else {
            throw ArchiveError.unsupportedFormat(archiveURL.pathExtension.uppercased())
        }

        let temporaryURL = archiveURL
            .deletingLastPathComponent()
            .appendingPathComponent(".stash-\(UUID().uuidString).tmp")

        let reader = try openForReadingRaw(url: archiveURL, password: password)
        defer { archive_read_free(reader) }

        let writer = try openForWriting(destination: temporaryURL,
                                        format: format,
                                        level: level,
                                        password: password)
        var finished = false
        defer {
            if !finished {
                archive_write_close(writer)
                try? FileManager.default.removeItem(at: temporaryURL)
            }
            archive_write_free(writer)
        }

        let totalBytes = fileSize(of: archiveURL) ?? 0
        var entry: OpaquePointer?
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)

        while true {
            if cancellation?.isCancelled == true { throw ArchiveError.cancelled }

            let status = archive_read_next_header(reader, &entry)
            if status == ArchiveStatus.eof { break }
            if status < ArchiveStatus.warn { throw ArchiveError.readFailed(ArchiveError.message(reader)) }
            guard let entry else { break }

            // Rebuilding writes a brand-new archive, so an encrypted source whose
            // format we cannot encrypt would come back out in the clear — editing
            // an encrypted 7z would quietly unlock the whole thing. This used to
            // be a full `list()` pass before the rebuild even started; asking the
            // reader we already have costs two C calls per entry instead, and
            // throwing here is just as safe because nothing is swapped into place
            // until the very end.
            if archive_read_has_encrypted_entries(reader) > 0
                || archive_entry_is_encrypted(entry) != 0 {
                guard format.supportsEncryption else {
                    throw ArchiveError.encryptionUnsupported(format.displayName)
                }
                guard let password, !password.isEmpty else {
                    throw ArchiveError.passwordRequired
                }
            }

            let path = archive_entry_pathname_utf8(entry).map { String(cString: $0) }
                ?? archive_entry_pathname(entry).map { String(cString: $0) }
                ?? ""
            guard shouldKeep(path) else { continue }

            progress?(ArchiveProgress(currentPath: path,
                                      completedUnits: ArchiveReader.bytesRead(reader),
                                      totalUnits: totalBytes))

            if archive_write_header(writer, entry) < ArchiveStatus.warn {
                throw ArchiveError.writeFailed(ArchiveError.message(writer))
            }
            while true {
                let read = buffer.withUnsafeMutableBytes {
                    archive_read_data(reader, $0.baseAddress, $0.count)
                }
                if read == 0 { break }
                if read < 0 { throw ArchiveError.readFailed(ArchiveError.message(reader)) }
                let wrote = buffer.withUnsafeBytes {
                    archive_write_data(writer, $0.baseAddress, Int(read))
                }
                if wrote < 0 { throw ArchiveError.writeFailed(ArchiveError.message(writer)) }
            }
        }

        for item in items {
            if cancellation?.isCancelled == true { throw ArchiveError.cancelled }
            progress?(ArchiveProgress(currentPath: item.entryPath,
                                      completedUnits: totalBytes,
                                      totalUnits: totalBytes))
            _ = try write(item: item, to: writer)
        }

        finished = true
        if archive_write_close(writer) < ArchiveStatus.warn {
            throw ArchiveError.writeFailed(ArchiveError.message(writer))
        }

        _ = try FileManager.default.replaceItemAt(archiveURL, withItemAt: temporaryURL)
    }

    // MARK: - Handle setup

    private static func openForWriting(destination: URL,
                                       format: ArchiveFormat,
                                       level: CompressionLevel,
                                       password: String?) throws -> OpaquePointer {
        _ = ArchiveEnvironment.prepare

        // libarchive's 7-Zip and tar writers have no encryption at all. They do not
        // complain about a passphrase, they simply ignore it — which hands back an
        // archive the caller believes is protected and is not. Refuse instead.
        if let password, !password.isEmpty, !format.supportsEncryption {
            throw ArchiveError.encryptionUnsupported(format.displayName)
        }

        guard let handle = archive_write_new() else {
            throw ArchiveError.writeFailed(String(localized: "libarchive başlatılamadı"))
        }

        var options: [String] = []

        /// libarchive answers ARCHIVE_WARN when a compressor was compiled out and
        /// it intends to fall back — for gzip/xz that fallback is shelling out to
        /// a binary the user may not have, and the silent result is an archive
        /// with the right extension and no compression at all. Refuse instead.
        func require(_ status: Int32, _ what: String) throws {
            guard status != ArchiveStatus.ok else { return }
            let detail = ArchiveError.message(handle)
            archive_write_free(handle)
            throw ArchiveError.unsupportedFormat("\(what) (\(detail))")
        }

        switch format {
        case .zip:
            try require(archive_write_set_format_zip(handle), "ZIP")
            options.append(level == .store ? "zip:compression=store" : "zip:compression=deflate")
            if level != .store { options.append("zip:compression-level=\(level.rawValue)") }
            if let password, !password.isEmpty {
                options.append("zip:encryption=aes256")
                password.withCString { _ = archive_write_set_passphrase(handle, $0) }
            }
        case .sevenZip:
            try require(archive_write_set_format_7zip(handle), "7z")
            options.append(level == .store ? "7zip:compression=copy" : "7zip:compression=lzma2")
            if level != .store { options.append("7zip:compression-level=\(level.rawValue)") }
        case .tar:
            try require(archive_write_set_format_pax_restricted(handle), "TAR")
            options.append("hdrcharset=UTF-8")
        case .tarGz:
            try require(archive_write_set_format_pax_restricted(handle), "TAR")
            try require(archive_write_add_filter_gzip(handle), "gzip")
            options.append("hdrcharset=UTF-8")
            options.append("gzip:compression-level=\(max(1, level.rawValue))")
        case .tarXz:
            try require(archive_write_set_format_pax_restricted(handle), "TAR")
            try require(archive_write_add_filter_xz(handle), "xz")
            options.append("hdrcharset=UTF-8")
            options.append("xz:compression-level=\(max(1, level.rawValue))")
        case .tarZst:
            try require(archive_write_set_format_pax_restricted(handle), "TAR")
            try require(archive_write_add_filter_zstd(handle), "zstd")
            options.append("hdrcharset=UTF-8")
            options.append("zstd:compression-level=\(max(1, level.rawValue * 2))")
        }

        if !options.isEmpty {
            let joined = options.joined(separator: ",")
            // Unsupported keys are reported but not fatal; a build of libarchive
            // without lzma would otherwise take the whole operation down.
            joined.withCString { _ = archive_write_set_options(handle, $0) }
        }

        let status = destination.path.withCString {
            archive_write_open_filename(handle, $0)
        }
        if status != ArchiveStatus.ok {
            let message = ArchiveError.message(handle)
            archive_write_free(handle)
            throw ArchiveError.writeFailed(message)
        }
        return handle
    }

    private static func openForReadingRaw(url: URL, password: String?) throws -> OpaquePointer {
        _ = ArchiveEnvironment.prepare

        guard let handle = archive_read_new() else {
            throw ArchiveError.openFailed(String(localized: "libarchive başlatılamadı"))
        }
        archive_read_support_filter_all(handle)
        archive_read_support_format_all(handle)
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

    // MARK: - Entry writing

    /// Writes one file or directory entry, returning the number of bytes consumed.
    @discardableResult
    private static func write(item: Item, to handle: OpaquePointer) throws -> Int64 {
        guard let entry = archive_entry_new() else {
            throw ArchiveError.writeFailed(String(localized: "entry ayrılamadı"))
        }
        defer { archive_entry_free(entry) }

        var info = stat()
        guard lstat(item.sourceURL.path, &info) == 0 else {
            throw ArchiveError.writeFailed(String(localized: "okunamadı: \(item.sourceURL.lastPathComponent)"))
        }

        archive_entry_copy_stat(entry, &info)
        item.entryPath.withCString { archive_entry_set_pathname_utf8(entry, $0) }

        if (info.st_mode & S_IFMT) == S_IFLNK {
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: item.sourceURL.path)) ?? ""
            target.withCString { archive_entry_set_symlink_utf8(entry, $0) }
            archive_entry_set_size(entry, 0)
        } else if item.isDirectory {
            archive_entry_set_size(entry, 0)
        }

        if archive_write_header(handle, entry) < ArchiveStatus.warn {
            throw ArchiveError.writeFailed(ArchiveError.message(handle))
        }

        guard !item.isDirectory, (info.st_mode & S_IFMT) == S_IFREG else { return 0 }

        let file = try FileHandle(forReadingFrom: item.sourceURL)
        defer { try? file.close() }

        var total: Int64 = 0
        while true {
            let chunk = try file.read(upToCount: 1024 * 256) ?? Data()
            if chunk.isEmpty { break }
            let wrote = chunk.withUnsafeBytes {
                archive_write_data(handle, $0.baseAddress, chunk.count)
            }
            if wrote < 0 { throw ArchiveError.writeFailed(ArchiveError.message(handle)) }
            total += Int64(chunk.count)
        }
        return total
    }

    // MARK: - Source enumeration

    /// Expands the dropped URLs into a flat item list, preserving folder structure.
    ///
    /// Entry names are relative to each source's own parent, so dropping
    /// `~/Desktop/Photos` yields `Photos/beach.jpg`, not the full home path.
    static func enumerateItems(from sources: [URL]) throws -> [Item] {
        let fileManager = FileManager.default
        var items: [Item] = []

        for original in sources {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: original.path, isDirectory: &isDirectory) else { continue }

            // The enumerator hands back canonical URLs, so the root has to be
            // canonical too: subtracting a `/var/...` prefix from a
            // `/private/var/...` child silently shifts every entry name by the
            // eight characters of "/private" and corrupts the archive layout.
            let source = original.canonicalFileURL
            let base = original.lastPathComponent

            guard isDirectory.boolValue else {
                items.append(Item(sourceURL: source, entryPath: base, isDirectory: false))
                continue
            }

            items.append(Item(sourceURL: source, entryPath: base, isDirectory: true))

            let prefix = source.path.hasSuffix("/") ? source.path : source.path + "/"
            let enumerator = fileManager.enumerator(at: source,
                                                    includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: [])
            while let child = enumerator?.nextObject() as? URL {
                // The enumerator builds its results from the canonical root we
                // handed it, so they are already canonical. Calling `realpath` on
                // every single file — which is what this did — costs a syscall per
                // entry that walks the whole path, and only the rare mismatch
                // needs it.
                var childPath = child.path
                if !childPath.hasPrefix(prefix) {
                    childPath = child.canonicalFileURL.path
                }
                // Anything that does not sit under the root is not ours to store.
                guard childPath.hasPrefix(prefix) else { continue }

                let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
                let relative = String(childPath.dropFirst(prefix.count))
                items.append(Item(sourceURL: child,
                                  entryPath: "\(base)/\(relative)",
                                  isDirectory: values?.isDirectory ?? false))
            }
        }
        return items
    }

    private static func fileSize(of url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0.map(Int64.init) }
    }

    /// Maps an existing archive's extension onto a format we can write back.
    private static func detectWritableFormat(for url: URL) -> ArchiveFormat? {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".zip") { return .zip }
        if name.hasSuffix(".7z") { return .sevenZip }
        // Order matters: `.tar.gz` ends in neither `.gz` alone nor `.tar`, but a
        // careless rearrangement that tested `.tar` first would rebuild every
        // compressed tarball as an uncompressed one.
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") { return .tarGz }
        if name.hasSuffix(".tar.xz") || name.hasSuffix(".txz") { return .tarXz }
        if name.hasSuffix(".tar.zst") || name.hasSuffix(".tzst") { return .tarZst }
        if name.hasSuffix(".tar") { return .tar }
        return nil
    }
}
