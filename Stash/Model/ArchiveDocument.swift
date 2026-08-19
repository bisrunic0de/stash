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
    var currentDirectory: ArchiveNode?
    var selection: Set<ArchiveNode.ID> = []

    /// Held in memory only, never written to Keychain or disk.
    var password: String?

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

        do {
            let listing = try await Task.detached(priority: .userInitiated) {
                try ArchiveReader.list(url: target, password: currentPassword)
            }.value

            let tree = ArchiveNode.tree(from: listing.entries)
            self.listing = listing
            self.root = tree
            self.nodesByID = ArchiveDocument.index(of: tree)
            self.currentDirectory = tree
            self.selection = []
            self.state = .ready
        } catch ArchiveError.passwordRequired {
            state = .needsPassword(retry: false)
        } catch ArchiveError.wrongPassword {
            state = .needsPassword(retry: true)
        } catch {
            state = .failed(error.localizedDescription)
        }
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
        state = .failed("Parola girilmediği için arşiv açılmadı.")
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
                 onConflict: ((URL) -> ConflictResolution)? = nil) async throws {
        // Folder paths are enough: the reader treats a selected folder as its whole
        // subtree, which also covers folders that are empty in the archive.
        let paths: Set<String>? = onlySelection && !selection.isEmpty
            ? Set(selectedNodes.map(\.path))
            : nil

        try await run(title: "Çıkarılıyor") { [url, password] cancellation, report in
            try ArchiveReader.extract(url: url,
                                      paths: paths,
                                      to: destination,
                                      password: password,
                                      onConflict: onConflict,
                                      cancellation: cancellation,
                                      progress: report)
        }
    }

    func testIntegrity() async throws {
        try await run(title: "Doğrulanıyor") { [url, password] cancellation, report in
            try ArchiveReader.test(url: url,
                                   password: password,
                                   cancellation: cancellation,
                                   progress: report)
        }
    }

    func addFiles(_ sources: [URL]) async throws {
        let insideDirectory = currentDirectory?.path ?? ""
        try await run(title: "Ekleniyor") { [url, password] cancellation, report in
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
        let paths = Set(selectedNodes.map(\.path))
        guard !paths.isEmpty else { throw ArchiveError.emptySelection }

        try await run(title: "Siliniyor") { [url, password] cancellation, report in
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
