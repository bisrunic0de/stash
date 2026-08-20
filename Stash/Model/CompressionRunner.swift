import Foundation
import Observation

/// Runs one compression job and publishes its progress.
///
/// The archive is built into a temporary file beside the destination and moved
/// into place only once it is complete. Writing straight to the destination used
/// to mean a cancelled or failed job deleted whatever was already at that path —
/// including a file the job never created.
@MainActor
@Observable
final class CompressionRunner {
    private(set) var activity: ArchiveDocument.Activity?
    private(set) var finishedURL: URL?
    private(set) var errorMessage: String?

    private var cancellation: ArchiveCancellation?

    func cancel() { cancellation?.cancel() }

    func run(_ request: CompressionRequest) async {
        let token = ArchiveCancellation()
        cancellation = token
        let title = String(localized: "Sıkıştırılıyor")
        activity = ArchiveDocument.Activity(title: title,
                                            detail: "",
                                            fraction: 0,
                                            isIndeterminate: true)
        defer { activity = nil; cancellation = nil }

        let partial = request.destination
            .deletingLastPathComponent()
            .appendingPathComponent(".stash-\(UUID().uuidString).tmp")

        let (stream, continuation) = AsyncStream<ArchiveProgress>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        let task = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            try ArchiveWriter.create(sources: request.sources,
                                     destination: partial,
                                     format: request.format,
                                     level: request.level,
                                     password: request.password,
                                     hidesFileNames: request.hidesFileNames,
                                     cancellation: token) { continuation.yield($0) }
        }

        for await progress in stream {
            activity = ArchiveDocument.Activity(title: title,
                                                detail: progress.currentPath,
                                                fraction: progress.fraction,
                                                isIndeterminate: progress.totalUnits == 0)
        }

        do {
            try await task.value
            try install(partial, at: request.destination)
            finishedURL = request.destination
        } catch ArchiveError.cancelled {
            // Only the half-written temporary goes; whatever sits at the
            // destination was never ours to touch.
            try? FileManager.default.removeItem(at: partial)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            errorMessage = error.localizedDescription
        }
    }

    /// Moves the finished archive onto the destination the user chose.
    ///
    /// The sheet has already asked about an existing file by this point, so a
    /// replacement here is one the user agreed to.
    private func install(_ partial: URL, at destination: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: partial)
        } else {
            try manager.moveItem(at: partial, to: destination)
        }
    }

    func clearError() { errorMessage = nil }
}
