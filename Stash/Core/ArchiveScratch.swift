import Foundation

/// The one place Stash unpacks things it did not put there on purpose.
///
/// Two features need scratch space: dragging an entry out to Finder, and opening
/// an archive whose names are hidden — the wrapper's contents have to land
/// somewhere seekable before they can be browsed. Both used to invent their own
/// directory and leave it behind. Keeping a single root means one sweep at launch
/// clears everything, which matters here: what lands in this folder is decrypted.
enum ArchiveScratch {

    static var root: URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("Stash-Scratch", isDirectory: true)
    }

    /// A fresh, empty directory under the scratch root.
    static func makeDirectory() throws -> URL {
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Removes everything earlier runs left behind. Called once at launch.
    static func clear() {
        try? FileManager.default.removeItem(at: root)
    }
}
