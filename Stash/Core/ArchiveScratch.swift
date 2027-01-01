import Foundation

/// The one place Stash unpacks things it did not put there on purpose.
///
/// Two features need scratch space: dragging an entry out to Finder, and opening
/// an archive whose names are hidden — the wrapper's contents have to land
/// somewhere seekable before they can be browsed. Keeping a single root means one
/// sweep clears everything, which matters here: what lands in this folder is
/// decrypted.
///
/// Each run owns a subfolder named after its process. Stash can briefly run twice
/// — changing the interface language starts a new copy before the old one quits —
/// and a sweep that emptied the whole root would delete the decrypted archive the
/// other copy is still reading from.
enum ArchiveScratch {

    static var root: URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("Stash-Scratch", isDirectory: true)
    }

    /// This run's own corner of the scratch root.
    private static var session: URL {
        root.appendingPathComponent(String(getpid()), isDirectory: true)
    }

    /// A fresh, empty directory for one piece of work.
    static func makeDirectory() throws -> URL {
        let directory = session.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Removes what earlier runs left behind, and nothing belonging to a run that
    /// is still going. Called once at launch.
    static func clear() {
        let manager = FileManager.default
        guard let sessions = try? manager.contentsOfDirectory(at: root,
                                                              includingPropertiesForKeys: nil) else {
            return
        }
        for folder in sessions {
            guard let pid = pid_t(folder.lastPathComponent) else {
                // Not one of ours, or left by an older layout: safe to drop.
                try? manager.removeItem(at: folder)
                continue
            }
            guard pid != getpid(), !isRunning(pid) else { continue }
            try? manager.removeItem(at: folder)
        }
    }

    /// Removes this run's scratch. Called on the way out, so the decrypted
    /// contents of a wrapper archive do not outlive the window that opened it.
    static func clearSession() {
        try? FileManager.default.removeItem(at: session)
    }

    /// `kill(pid, 0)` delivers nothing; it only reports whether the process is
    /// there. `EPERM` means it exists and belongs to someone else.
    private static func isRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}
