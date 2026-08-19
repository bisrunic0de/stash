import Foundation

/// A request from the Finder extension to the main app.
///
/// The two processes are separate and the extension is sandboxed, so the command
/// travels as a distributed notification (when the app is already running) and as
/// launch arguments (when it is not). Both paths carry the same payload.
struct StashCommand: Codable, Equatable {
    enum Action: String, Codable {
        /// Open the compression sheet for the selected files.
        case compress
        /// Same, with the password field pre-focused.
        case compressEncrypted
        /// Extract into a folder next to the archive, no UI.
        case extractHere
        /// Open the archive in the browser window.
        case open
    }

    var action: Action
    var paths: [String]

    var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }

    /// Notification name both sides agree on.
    static let notificationName = Notification.Name("com.mfk.Stash.command")

    // MARK: - Transport

    var userInfo: [String: Any] {
        ["action": action.rawValue, "paths": paths]
    }

    init(action: Action, paths: [String]) {
        self.action = action
        self.paths = paths
    }

    init?(userInfo: [AnyHashable: Any]?) {
        guard let raw = userInfo?["action"] as? String,
              let action = Action(rawValue: raw),
              let paths = userInfo?["paths"] as? [String] else { return nil }
        self.init(action: action, paths: paths)
    }

    /// Parses `--stash-action <action> --stash-paths <p1> <p2> …` from a launch.
    init?(arguments: [String]) {
        guard let actionIndex = arguments.firstIndex(of: "--stash-action"),
              arguments.index(after: actionIndex) < arguments.endIndex,
              let action = Action(rawValue: arguments[arguments.index(after: actionIndex)])
        else { return nil }

        var paths: [String] = []
        if let pathsIndex = arguments.firstIndex(of: "--stash-paths") {
            for argument in arguments[arguments.index(after: pathsIndex)...] {
                if argument.hasPrefix("--") { break }
                paths.append(argument)
            }
        }
        self.init(action: action, paths: paths)
    }

    var launchArguments: [String] {
        ["--stash-action", action.rawValue, "--stash-paths"] + paths
    }
}

/// File extensions Stash treats as archives it can open.
enum ArchiveDetection {
    /// Only what libarchive can actually open. `dmg` and `msi` were in this list
    /// and are not readable formats, so claiming them meant "Open with Stash"
    /// appeared on files the app could only fail on.
    static let readableExtensions: Set<String> = [
        "zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "xz", "txz",
        "lz", "lzma", "zst", "tzst", "lz4", "cab", "iso", "cpio", "ar", "lha", "lzh",
        "war", "jar", "xar", "pkg", "deb", "rpm"
    ]

    static func isArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tar.xz")
            || name.hasSuffix(".tar.bz2") || name.hasSuffix(".tar.zst") {
            return true
        }
        return readableExtensions.contains(url.pathExtension.lowercased())
    }
}
