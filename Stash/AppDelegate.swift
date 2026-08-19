import AppKit

/// Application lifecycle, Finder hand-off, and the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var launchHandledFiles = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        // The Finder extension talks to us two ways: a distributed notification
        // when we are already running, and launch arguments when we are not.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleRemoteCommand(_:)),
            name: StashCommand.notificationName,
            object: nil
        )

        if let command = StashCommand(arguments: CommandLine.arguments) {
            launchHandledFiles = true
            perform(command)
        }
    }

    /// AppKit asks for an untitled document only when the launch carried no files,
    /// which is exactly when the welcome window should appear. Opening it from
    /// `applicationDidFinishLaunching` instead would race `application(_:open:)`
    /// and leave a stray welcome window behind every double-clicked archive.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        !launchHandledFiles
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        guard !launchHandledFiles else { return false }
        WindowManager.shared.showWelcome()
        return true
    }

    /// Double-clicking an archive, or "Open With → Stash".
    ///
    /// A mixed selection gets both treatments, each on the files it belongs to.
    /// The loop this replaces opened the archives *and* then fed everything —
    /// archives included — into a new compression, so one double-click started two
    /// unrelated jobs.
    func application(_ application: NSApplication, open urls: [URL]) {
        launchHandledFiles = true

        let archives = urls.filter(ArchiveDetection.isArchive)
        let others = urls.filter { !ArchiveDetection.isArchive($0) }

        archives.forEach { WindowManager.shared.openArchive(at: $0) }
        if !others.isEmpty {
            WindowManager.shared.startCompression(sources: others)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowManager.shared.showWelcome() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Commands

    @objc private func handleRemoteCommand(_ notification: Notification) {
        guard let command = StashCommand(userInfo: notification.userInfo) else { return }
        Task { @MainActor in perform(command) }
    }

    @MainActor
    private func perform(_ command: StashCommand) {
        let urls = command.urls
        guard !urls.isEmpty else { return }

        switch command.action {
        case .compress:
            WindowManager.shared.startCompression(sources: urls)
        case .compressEncrypted:
            WindowManager.shared.startCompression(sources: urls, encrypted: true)
        case .extractHere:
            WindowManager.shared.extractInPlace(archives: urls.filter(ArchiveDetection.isArchive))
        case .open:
            urls.filter(ArchiveDetection.isArchive).forEach { WindowManager.shared.openArchive(at: $0) }
        }
    }

    // MARK: - Menu

    @objc private func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        MainActor.assumeIsolated {
            panel.urls.forEach { WindowManager.shared.openArchive(at: $0) }
        }
    }

    @objc private func newArchive(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Seç"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        MainActor.assumeIsolated {
            WindowManager.shared.startCompression(sources: panel.urls)
        }
    }

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Stash Hakkında", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Stash'yi Gizle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Dosya")
        fileMenu.addItem(withTitle: "Yeni Arşiv…", action: #selector(newArchive(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Arşiv Aç…", action: #selector(openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Pencereyi Kapat", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Düzen")
        editMenu.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Tümünü Seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
