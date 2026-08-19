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
        visibleChildren.filter { selection.contains($0.id) }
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
    func extract(to destination: URL, onlySelection: Bool) async throws {
        let paths: Set<String>? = onlySelection && !selection.isEmpty
            ? Set(selectedNodes.flatMap(\.descendantPaths))
            : nil

        try await run(title: "Çıkarılıyor") { [url, password] cancellation, report in
            try ArchiveReader.extract(url: url,
                                      paths: paths,
                                      to: destination,
                                      password: password,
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
        guard !paths.isEmpty else { return }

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
