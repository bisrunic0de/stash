import Foundation
import Observation

/// Runs one compression job and publishes its progress.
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
        activity = ArchiveDocument.Activity(title: "Sıkıştırılıyor",
                                            detail: "",
                                            fraction: 0,
                                            isIndeterminate: true)
        defer { activity = nil; cancellation = nil }

        let (stream, continuation) = AsyncStream<ArchiveProgress>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        let task = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            try ArchiveWriter.create(sources: request.sources,
                                     destination: request.destination,
                                     format: request.format,
                                     level: request.level,
                                     password: request.password,
                                     cancellation: token) { continuation.yield($0) }
        }

        for await progress in stream {
            activity = ArchiveDocument.Activity(title: "Sıkıştırılıyor",
                                                detail: progress.currentPath,
                                                fraction: progress.fraction,
                                                isIndeterminate: progress.totalUnits == 0)
        }

        do {
            try await task.value
            finishedURL = request.destination
        } catch ArchiveError.cancelled {
            // The half-written archive is useless; don't leave it behind.
            try? FileManager.default.removeItem(at: request.destination)
        } catch {
            try? FileManager.default.removeItem(at: request.destination)
            errorMessage = error.localizedDescription
        }
    }

    func clearError() { errorMessage = nil }
}
