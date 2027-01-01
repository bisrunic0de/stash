import Foundation
import Observation

/// The view model behind one archive browser window.
///
/// Reading happens off the main actor; every published mutation hops back on.
@MainActor
@Observable
final class ArchiveDocument {

    enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case needsPassword(retry: Bool)
        case failed(String)
    }

    let url: URL

    private(set) var state: LoadState = .idle
    private(set) var listing: ArchiveListing?
    private(set) var root: ArchiveNode?

    /// Every node in the tree, by id.
    ///
    /// The table's selection is a set of ids that may name a node anywhere in the
    /// archive — searching lists matches from every folder at once. Resolving them
    /// against the current folder's children only, as this once did, made the
    /// selection evaluate to nothing the moment a search was active, and extract
    /// and delete then did nothing at all without reporting anything.
    private var nodesByID: [ArchiveNode.ID: ArchiveNode] = [:]

    /// The folder currently shown in the table.
    var currentDirectory: ArchiveNode? { didSet { refreshRows() } }
    var selection: Set<ArchiveNode.ID> = []

    /// The search box's text. It lives here rather than in the view because the
    /// rows it produces are cached, and a cache needs somewhere to live.
    var searchText: String = "" {
        didSet { if searchText != oldValue { refreshRows() } }
    }

    /// What the table shows: the current folder's children, or every match when a
    /// search is running.
    ///
    /// Computed once per change instead of once per frame. As a view property it
    /// walked the whole tree and sorted it on every redraw — and a redraw happens
    /// on every progress tick, which fires tens of thousands of times a second
    /// during an extraction.
    private(set) var rows: [ArchiveNode] = []

    /// Bumped whenever `rows` becomes a different list, so the table can tell a
    /// real change from a redraw and skip reloading itself for nothing.
    private(set) var rowsVersion = 0

    /// The archive's size on disk, read once at load rather than `stat`ed on
    /// every redraw for the status bar.
    private(set) var archiveByteSize: Int64 = 0

    private func refreshRows() {
        defer { rowsVersion &+= 1 }

        guard !searchText.isEmpty else {
            rows = currentDirectory?.children ?? []
            return
        }
        guard let root else {
            rows = []
            return
        }

        var matches: [ArchiveNode] = []
        var stack = root.children
        while let node = stack.popLast() {
            if node.name.localizedCaseInsensitiveContains(searchText) {
                matches.append(node)
            }
            stack.append(contentsOf: node.children)
        }
        rows = matches.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Held in memory only, never written to Keychain or disk.
    var password: String?

    /// The decrypted inner archive, when this document is a name-hiding wrapper.
    ///
    /// Browsing needs a seekable file, so the wrapper's single entry is unpacked to
    /// scratch space and read from there. That file is decrypted user data sitting
    /// on disk, which is why it is deleted the moment the document goes away and
    /// the whole scratch root is swept at launch.
    private var unwrapped: URL?

    /// Holds the scratch directory for exactly as long as the document does.
    ///
    /// The cleanup lives in this box rather than the document's own `deinit`
    /// because a `@MainActor` type cannot touch its state from one — and a
    /// decrypted copy of someone's files is not something to leave lying around
    /// while we argue with the isolation checker.
    private final class ScratchDirectory {
        let url: URL
        init(_ url: URL) { self.url = url }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private var scratch: ScratchDirectory?

    /// True when what is on screen came out of a wrapper rather than the file itself.
    var isWrapped: Bool { unwrapped != nil }

    /// Wrapper contents are read-only: writing back would mean rebuilding both
    /// layers, and adding a file to the outer ZIP would sit it *beside* the
    /// wrapper, in the clear, next to the thing that was meant to hide it.
    var canEdit: Bool { !isWrapped }

    /// Set while a long operation is running; drives the progress sheet.
    private(set) var activity: Activity?

    struct Activity: Equatable {
        var title: String
        var detail: String
        var fraction: Double
        var isIndeterminate: Bool
    }

    private var cancellation: ArchiveCancellation?

    init(url: URL) {
        self.url = url
    }

    var title: String { url.lastPathComponent }

    /// Breadcrumb from the root down to the current folder.
    var breadcrumb: [ArchiveNode] {
        guard var node = currentDirectory else { return [] }
        var trail = [node]
        while let parent = node.parent {
            trail.insert(parent, at: 0)
            node = parent
        }
        return trail
    }

    var visibleChildren: [ArchiveNode] {
        currentDirectory?.children ?? []
    }

    var selectedNodes: [ArchiveNode] {
        selection.compactMap { nodesByID[$0] }
    }

    // MARK: - Loading

    func load() async {
        state = .loading
        let target = url
        let currentPassword = password
        discardUnwrapped()

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try ArchiveDocument.read(url: target, password: currentPassword)
            }.value

            let listing = result.listing
            self.unwrapped = result.unwrapped
            self.scratch = result.unwrapped.map { ScratchDirectory($0.deletingLastPathComponent()) }

            let tree = ArchiveNode.tree(from: listing.entries)
            self.listing = listing
            self.root = tree
            self.nodesByID = ArchiveDocument.index(of: tree)
            self.archiveByteSize = result.byteSize
            self.selection = []
            self.currentDirectory = tree   // refreshes the rows
            self.state = .ready
        } catch ArchiveError.passwordRequired {
            state = .needsPassword(retry: false)
        } catch ArchiveError.wrongPassword, ArchiveError.wrongPasswordOrDamaged {
            state = .needsPassword(retry: true)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private struct LoadResult {
        var listing: ArchiveListing
        var unwrapped: URL?
        var byteSize: Int64
    }

    /// Lists the archive, transparently stepping inside a name-hiding wrapper.
    nonisolated private static func read(url: URL, password: String?) throws -> LoadResult {
        let byteSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0

        let listing = try ArchiveReader.list(url: url, password: password)
        guard let entry = wrapperEntry(in: listing) else {
            return LoadResult(listing: listing, unwrapped: nil, byteSize: byteSize)
        }

        let scratch = try ArchiveScratch.makeDirectory()
        let inner = scratch.appendingPathComponent(entry.path)
        var display: ArchiveListing
        do {
            try ArchiveReader.extract(url: url,
                                      paths: [entry.path],
                                      to: scratch,
                                      password: password)
            display = try ArchiveReader.list(url: inner)
        } catch {
            // What is in there is a decrypted copy of someone's files. If we
            // cannot go on with it, it does not get to linger.
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
        // The inner archive is plain; the protection belongs to the outer one, and
        // that is what the window should keep reporting.
        display.url = url
        display.isEncrypted = true
        return LoadResult(listing: display, unwrapped: inner, byteSize: byteSize)
    }

    /// The single opaque entry of an archive Stash built with names hidden.
    ///
    /// Matched by exact name rather than by shape, on purpose: an encrypted ZIP
    /// that merely happens to hold one tarball is somebody else's archive, and
    /// silently opening a layer deeper would misrepresent what they have.
    nonisolated private static func wrapperEntry(in listing: ArchiveListing) -> ArchiveEntryInfo? {
        guard listing.isEncrypted else { return nil }
        let files = listing.entries.filter { !$0.isDirectory }
        guard files.count == 1, let only = files.first,
              only.path == ArchiveWriter.hiddenContentsName else { return nil }
        return only
    }

    /// Deletes the decrypted copy as soon as it is no longer on screen.
    private func discardUnwrapped() {
        scratch = nil
        unwrapped = nil
    }

    /// Flattens the tree into an id lookup, root included.
    private static func index(of root: ArchiveNode) -> [ArchiveNode.ID: ArchiveNode] {
        var table: [ArchiveNode.ID: ArchiveNode] = [:]
        var stack = [root]
        while let node = stack.popLast() {
            table[node.id] = node
            stack.append(contentsOf: node.children)
        }
        return table
    }

    func submit(password: String) async {
        self.password = password
        await load()
    }

    /// The user declined to supply a password, so the archive stays closed.
    ///
    /// Leaving `state` on `.needsPassword` would make the prompt reappear the
    /// moment it was dismissed, since that state is what asks for it.
    func declinePassword() {
        password = nil
        state = .failed(String(localized: "Parola girilmediği için arşiv açılmadı."))
    }

    // MARK: - Navigation

    func open(_ node: ArchiveNode) {
        guard node.isDirectory else { return }
        currentDirectory = node
        selection = []
    }

    func navigateUp() {
        guard let parent = currentDirectory?.parent else { return }
        currentDirectory = parent
        selection = []
    }

    func navigate(to node: ArchiveNode) {
        currentDirectory = node
        selection = []
    }

    // MARK: - Operations

    /// Extracts the selection, or everything when nothing is selected.
    ///
    /// - Parameter onConflict: asked about every file that already exists at the
    ///   destination. Without it the reader keeps both copies rather than
    ///   overwriting, so a caller that forgets cannot destroy anything.
    func extract(to destination: URL,
                 onlySelection: Bool,
                 onConflict: (@Sendable (URL) -> ConflictResolution)? = nil) async throws {
        // Folder paths are enough: the reader treats a selected folder as its whole
        // subtree, which also covers folders that are empty in the archive.
        let paths: Set<String>? = onlySelection && !selection.isEmpty
            ? Set(selectedNodes.map(\.path))
            : nil

        try await run(title: String(localized: "Çıkarılıyor")) { [contentURL, contentPassword] cancellation, report in
            try ArchiveReader.extract(url: contentURL,
                                      paths: paths,
                                      to: destination,
                                      password: contentPassword,
                                      onConflict: onConflict,
                                      cancellation: cancellation,
                                      progress: report)
        }
    }

    func testIntegrity() async throws {
        try await run(title: String(localized: "Doğrulanıyor")) { [contentURL, contentPassword] cancellation, report in
            try ArchiveReader.test(url: contentURL,
                                   password: contentPassword,
                                   cancellation: cancellation,
                                   progress: report)
        }
    }

    /// What the file operations read from: the wrapper's contents when there is
    /// one, the archive itself otherwise.
    var contentURL: URL { unwrapped ?? url }

    /// The inner archive is not itself encrypted; only the wrapper was.
    var contentPassword: String? { unwrapped == nil ? password : nil }

    /// - Parameter folder: where inside the archive the files should land. Nil
    ///   means the folder currently on screen, which is what a drop on empty
    ///   space or a toolbar click implies.
    func addFiles(_ sources: [URL], into folder: ArchiveNode? = nil) async throws {
        guard canEdit else { throw ArchiveError.readOnlyArchive }
        let insideDirectory = (folder ?? currentDirectory)?.path ?? ""
        try await run(title: String(localized: "Ekleniyor")) { [url, password] cancellation, report in
            try ArchiveWriter.add(sources: sources,
                                  to: url,
                                  insideDirectory: insideDirectory,
                                  password: password,
                                  cancellation: cancellation,
                                  progress: report)
        }
        await load()
    }

    func removeSelection() async throws {
        guard canEdit else { throw ArchiveError.readOnlyArchive }
        let paths = Set(selectedNodes.map(\.path))
        guard !paths.isEmpty else { throw ArchiveError.emptySelection }

        try await run(title: String(localized: "Siliniyor")) { [url, password] cancellation, report in
            try ArchiveWriter.remove(paths: paths,
                                     from: url,
                                     password: password,
                                     cancellation: cancellation,
                                     progress: report)
        }
        await load()
    }

    func cancelActivity() {
        cancellation?.cancel()
    }

    // MARK: - Drag extraction

    /// True while the progress sheet belongs to a drag rather than to `run`.
    private var dragOwnsActivity = false

    /// Shows the progress sheet for files being dragged out of the archive.
    ///
    /// A drag that starts while another operation is running leaves that
    /// operation's sheet alone — it owns the window, and stealing it would put a
    /// cancel button in front of the user that stops the wrong thing.
    func beginDragActivity(_ name: String, cancellation token: ArchiveCancellation) {
        guard activity == nil else { return }
        dragOwnsActivity = true
        cancellation = token
        activity = Activity(title: String(localized: "Çıkarılıyor"),
                            detail: name,
                            fraction: 0,
                            isIndeterminate: true)
    }

    func updateDragActivity(_ progress: ArchiveProgress) {
        guard dragOwnsActivity else { return }
        activity = Activity(title: String(localized: "Çıkarılıyor"),
                            detail: progress.currentPath,
                            fraction: progress.fraction,
                            isIndeterminate: progress.totalUnits == 0)
    }

    func endDragActivity() {
        guard dragOwnsActivity else { return }
        dragOwnsActivity = false
        activity = nil
        cancellation = nil
    }

    /// Runs `work` on a background thread while publishing progress to the UI.
    private func run(title: String,
                     _ work: @escaping @Sendable (ArchiveCancellation, @escaping (ArchiveProgress) -> Void) throws -> Void) async throws {
        let token = ArchiveCancellation()
        cancellation = token
        activity = Activity(title: title, detail: "", fraction: 0, isIndeterminate: true)
        defer { activity = nil; cancellation = nil }

        // Progress arrives from a worker thread far faster than the UI can use it;
        // the stream lets SwiftUI coalesce updates instead of hopping per block.
        let (stream, continuation) = AsyncStream<ArchiveProgress>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        let task = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            try work(token) { continuation.yield($0) }
        }

        for await progress in stream {
            activity = Activity(title: title,
                                detail: progress.currentPath,
                                fraction: progress.fraction,
                                isIndeterminate: progress.totalUnits == 0)
        }
        try await task.value
    }
}
