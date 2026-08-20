import AppKit
import SwiftUI

/// Owns every window Stash puts on screen.
///
/// SwiftUI's `WindowGroup` cannot express "one window per archive, opened from an
/// AppKit `application(_:open:)` callback" without a lot of indirection, so the
/// windows are plain `NSWindow`s hosting SwiftUI views.
///
/// Windows are addressed by an id rather than by the `NSWindow` itself. A view's
/// "close me" callback used to capture the window variable directly, and since the
/// window owns the hosting controller that owns the view that owns the callback,
/// nothing was ever released — every archive opened stayed in memory with its
/// whole entry tree. An id is a value, so the cycle never forms.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var windows: [UUID: NSWindow] = [:]
    private var observers: [UUID: NSObjectProtocol] = [:]
    private var documentWindows: [URL: UUID] = [:]
    private var welcomeWindow: UUID?

    // MARK: - Welcome

    func showWelcome() {
        if let welcomeWindow, let window = windows[welcomeWindow] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        welcomeWindow = present(title: "Stash", resizable: true) { _ in
            WelcomeView(
                onOpenArchive: { urls in urls.forEach { WindowManager.shared.openArchive(at: $0) } },
                onCompress: { urls in WindowManager.shared.startCompression(sources: urls) }
            )
        }
    }

    // MARK: - Archive browser

    func openArchive(at url: URL) {
        if let id = documentWindows[url], let window = windows[id] {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let document = ArchiveDocument(url: url)
        let id = present(title: url.lastPathComponent,
                         resizable: true,
                         size: NSSize(width: 860, height: 520)) { [weak self] id in
            ArchiveBrowserView(document: document) { self?.close(id) }
        }
        documentWindows[url] = id

        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    // MARK: - Compression

    func startCompression(sources: [URL], encrypted: Bool = false) {
        guard !sources.isEmpty else { return }

        _ = present(title: String(localized: "Arşiv oluştur"), resizable: false) { [weak self] id in
            CompressWindow(sources: sources, startEncrypted: encrypted) { self?.close(id) }
        }
    }

    /// Extracts beside the archive — the Finder "extract here" action.
    ///
    /// Runs behind a progress window so the work is visible and can be cancelled,
    /// and asks before touching any file that is already there.
    func extractInPlace(archives: [URL]) {
        for archive in archives {
            let destination = archive
                .deletingLastPathComponent()
                .appendingPathComponent(Self.folderName(for: archive))
                .nonConflictingURL

            let document = ArchiveDocument(url: archive)
            let resolver = ConflictResolver(archiveName: archive.lastPathComponent)

            let id = present(title: archive.lastPathComponent, resizable: false) { _ in
                ExtractProgressView(document: document) { document.cancelActivity() }
            }

            Task {
                do {
                    try await document.extract(to: destination,
                                               onlySelection: false,
                                               onConflict: resolver.resolve)
                    close(id)
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                } catch ArchiveError.cancelled {
                    close(id)
                } catch ArchiveError.passwordRequired, ArchiveError.wrongPassword {
                    // Encrypted archives need the browser window to ask for a password.
                    close(id)
                    openArchive(at: archive)
                } catch {
                    close(id)
                    presentError(error, context: archive.lastPathComponent)
                }
            }
        }
    }

    /// The folder an archive should unpack into: `photos.tar.gz` gives `photos`,
    /// not `photos.tar`.
    private static func folderName(for archive: URL) -> String {
        let name = archive.lastPathComponent
        let lowercased = name.lowercased()
        for suffix in [".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".tar.lz4"]
        where lowercased.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return archive.deletingPathExtension().lastPathComponent
    }

    // MARK: - Plumbing

    /// Builds, registers and shows a window, handing its id to the view it hosts.
    @discardableResult
    private func present<Content: View>(title: String,
                                        resizable: Bool,
                                        size: NSSize? = nil,
                                        content: (UUID) -> Content) -> UUID {
        let id = UUID()

        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                              styleMask: style,
                              backing: .buffered,
                              defer: false)
        window.title = title
        window.contentViewController = NSHostingController(rootView: content(id))
        window.isReleasedWhenClosed = false
        window.titlebarSeparatorStyle = .automatic
        if let size { window.setContentSize(size) }
        window.center()

        windows[id] = window
        observers[id] = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { WindowManager.shared.forget(id) }
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return id
    }

    private func close(_ id: UUID) {
        windows[id]?.close()
    }

    private func forget(_ id: UUID) {
        if let observer = observers.removeValue(forKey: id) {
            NotificationCenter.default.removeObserver(observer)
        }
        windows.removeValue(forKey: id)
        documentWindows = documentWindows.filter { $0.value != id }
        if welcomeWindow == id { welcomeWindow = nil }
    }

    private func presentError(_ error: Error, context: String) {
        let alert = NSAlert()
        alert.messageText = context
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
