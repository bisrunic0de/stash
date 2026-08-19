import AppKit
import SwiftUI

/// Owns every window Stash puts on screen.
///
/// SwiftUI's `WindowGroup` cannot express "one window per archive, opened from an
/// AppKit `application(_:open:)` callback" without a lot of indirection, so the
/// windows are plain `NSWindow`s hosting SwiftUI views.
@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var windows: [NSWindow] = []
    private var documentWindows: [URL: NSWindow] = [:]
    private var welcomeWindow: NSWindow?

    // MARK: - Welcome

    func showWelcome() {
        if let welcomeWindow {
            welcomeWindow.makeKeyAndOrderFront(nil)
            return
        }
        let view = WelcomeView(
            onOpenArchive: { urls in urls.forEach { WindowManager.shared.openArchive(at: $0) } },
            onCompress: { urls in WindowManager.shared.startCompression(sources: urls) }
        )
        let window = makeWindow(title: "Stash", content: view, resizable: true)
        window.center()
        welcomeWindow = window
        present(window)
    }

    // MARK: - Archive browser

    func openArchive(at url: URL) {
        if let existing = documentWindows[url] {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let document = ArchiveDocument(url: url)
        var window: NSWindow!
        let view = ArchiveBrowserView(document: document) { [weak self] in
            self?.close(window)
        }
        window = makeWindow(title: url.lastPathComponent, content: view, resizable: true)
        window.setContentSize(NSSize(width: 860, height: 520))
        window.center()
        documentWindows[url] = window
        present(window)

        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    // MARK: - Compression

    func startCompression(sources: [URL], encrypted: Bool = false) {
        guard !sources.isEmpty else { return }

        var window: NSWindow!
        let view = CompressWindow(sources: sources, startEncrypted: encrypted) { [weak self] in
            self?.close(window)
        }
        window = makeWindow(title: "Arşiv oluştur", content: view, resizable: false)
        window.center()
        present(window)
    }

    /// Extracts without any UI beyond a progress window — the Finder "extract here" action.
    func extractInPlace(archives: [URL]) {
        for archive in archives {
            let destination = archive
                .deletingLastPathComponent()
                .appendingPathComponent(archive.deletingPathExtension().lastPathComponent)

            let document = ArchiveDocument(url: archive)
            Task {
                do {
                    try await document.extract(to: destination, onlySelection: false)
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                } catch ArchiveError.passwordRequired, ArchiveError.wrongPassword {
                    // Encrypted archives need the browser window to ask for a password.
                    openArchive(at: archive)
                } catch ArchiveError.cancelled {
                    return
                } catch {
                    presentError(error, context: archive.lastPathComponent)
                }
            }
        }
    }

    // MARK: - Plumbing

    private func makeWindow(title: String, content: some View, resizable: Bool) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                              styleMask: style,
                              backing: .buffered,
                              defer: false)
        window.title = title
        window.contentViewController = NSHostingController(rootView: content)
        window.isReleasedWhenClosed = false
        window.titlebarSeparatorStyle = .automatic
        return window
    }

    private func present(_ window: NSWindow) {
        windows.append(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: window,
                                               queue: .main) { [weak self] notification in
            guard let closed = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated { self?.forget(closed) }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func close(_ window: NSWindow?) {
        window?.close()
    }

    private func forget(_ window: NSWindow) {
        windows.removeAll { $0 === window }
        documentWindows = documentWindows.filter { $0.value !== window }
        if welcomeWindow === window { welcomeWindow = nil }
    }

    private func presentError(_ error: Error, context: String) {
        let alert = NSAlert()
        alert.messageText = context
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
