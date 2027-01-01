import Foundation

/// A request from the Finder extension to the main app.
///
/// The two processes are separate and the extension is sandboxed, so the command
/// travels as a URL that LaunchServices delivers — `stash://compress?path=…`.
///
/// It used to travel two ways: a distributed notification when the app was
/// already running, and launch arguments when it was not. The first half did not
/// work. App Sandbox blocks a sandboxed process from posting distributed
/// notifications outright ("attempt to post distributed notification … thwarted
/// by sandboxing"), and a Finder extension has no choice about being sandboxed —
/// so every right-click command was silently dropped whenever Stash happened to
/// be open. A URL covers both cases with one mechanism: LaunchServices hands it
/// to the running app, or launches the app and then hands it over.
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

    /// The scheme declared in Info.plist and used by the extension.
    static let urlScheme = "stash"

    init(action: Action, paths: [String]) {
        self.action = action
        self.paths = paths
    }

    // MARK: - Transport

    /// `stash://<action>?path=…&path=…`
    ///
    /// One query item per path rather than a joined string: percent-encoding then
    /// handles every separator a file name is allowed to contain, and Turkish
    /// names with spaces or slashes need no special case.
    var url: URL? {
        var components = URLComponents()
        components.scheme = Self.urlScheme
        components.host = action.rawValue
        components.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
        return components.url
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.urlScheme,
              let host = url.host,
              let action = Action(rawValue: host),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }

        let paths = (components.queryItems ?? [])
            .filter { $0.name == "path" }
            .compactMap(\.value)
        self.init(action: action, paths: paths)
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
