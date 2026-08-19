import Foundation

/// One-time process setup libarchive depends on.
///
/// libarchive converts filenames through the C locale's multibyte routines. In a
/// process that never calls `setlocale`, the locale is "C", every non-ASCII name
/// fails to convert, and the conversion returns NULL — which libarchive's pax
/// writer then hands straight to `strlen`. The result is a hard crash on any
/// filename containing, say, a Turkish `ğ`.
///
/// Cocoa apps do not call `setlocale` for you, so the wrapper does it itself the
/// first time an archive handle is opened. Doing it here rather than in the app
/// delegate means command-line tools and tests built on `Core` are safe too.
enum ArchiveEnvironment {
    static let prepare: Void = {
        // The C locale only ever needs to agree that bytes are UTF-8; the user's
        // real locale governs formatting elsewhere through Foundation.
        if setlocale(LC_ALL, "") == nil || String(cString: setlocale(LC_CTYPE, nil)) == "C" {
            setlocale(LC_ALL, "en_US.UTF-8")
        }
    }()
}

extension URL {
    /// The file's true path, with every symlink component resolved.
    ///
    /// `resolvingSymlinksInPath()` is the obvious choice and the wrong one: it
    /// treats `/var` and `/private/var` as interchangeable and returns the short
    /// form, so two URLs for the same file can disagree on their prefix. Every
    /// path comparison here goes through `realpath(3)` instead.
    var canonicalFileURL: URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(path, &buffer) != nil else { return standardizedFileURL }
        return URL(fileURLWithPath: String(cString: buffer))
    }
}
