import AppKit

/// Application lifecycle, Finder hand-off, and the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var launchHandledFiles = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        // Drags that were never dropped, and the decrypted contents of wrapper
        // archives, are left behind in the temporary directory. Sweep the previous
        // run's before doing anything else.
        ArchiveScratch.clear()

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

    /// Double-clicking an archive, "Open With → Stash", or a `stash://` command
    /// from the Finder extension — LaunchServices delivers all three here.
    ///
    /// A mixed file selection gets both treatments, each on the files it belongs
    /// to. The loop this replaces opened the archives *and* then fed everything —
    /// archives included — into a new compression, so one double-click started two
    /// unrelated jobs.
    func application(_ application: NSApplication, open urls: [URL]) {
        launchHandledFiles = true

        let commands = urls.compactMap(StashCommand.init(url:))
        for command in commands { perform(command) }

        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return }

        let archives = files.filter(ArchiveDetection.isArchive)
        let others = files.filter { !ArchiveDetection.isArchive($0) }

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

    /// Decrypted copies of wrapper archives live in this run's scratch folder.
    /// They have no business outliving the run.
    func applicationWillTerminate(_ notification: Notification) {
        ArchiveScratch.clearSession()
    }

    // MARK: - Commands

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

    @MainActor
    @objc private func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        MainActor.assumeIsolated {
            panel.urls.forEach { WindowManager.shared.openArchive(at: $0) }
        }
    }

    @MainActor
    @objc private func newArchive(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "Seç")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        MainActor.assumeIsolated {
            WindowManager.shared.startCompression(sources: panel.urls)
        }
    }

    @MainActor
    private func buildLanguageMenu() -> NSMenu {
        let menu = NSMenu()
        let current = AppLanguage.current
        for language in AppLanguage.allCases {
            let item = NSMenuItem(title: language.title,
                                  action: #selector(changeLanguage(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = language.rawValue
            item.state = language == current ? .on : .off
            menu.addItem(item)
            if language == .system { menu.addItem(.separator()) }
        }
        return menu
    }

    @MainActor
    @objc private func changeLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let language = AppLanguage(rawValue: raw),
              language != AppLanguage.current else { return }

        // Menu actions arrive on the main thread; the rest of this file makes the
        // same promise the same way.
        MainActor.assumeIsolated {
            AppLanguage.choose(language)
            buildMenu()
        }
    }

    @MainActor
    private func buildMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "Stash Hakkında"),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())

        let languageItem = NSMenuItem(title: String(localized: "Dil"), action: nil, keyEquivalent: "")
        languageItem.submenu = buildLanguageMenu()
        appMenu.addItem(languageItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Stash'yi Gizle"),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: String(localized: "Çık"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: String(localized: "Dosya"))
        fileMenu.addItem(withTitle: String(localized: "Yeni Arşiv…"),
                         action: #selector(newArchive(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: String(localized: "Arşiv Aç…"),
                         action: #selector(openDocument(_:)), keyEquivalent: "o")

        // Every archive opened is recorded in macOS's recent-documents list, which
        // is what makes the Dock menu and this submenu work. Keeping a history the
        // user can neither see nor erase is indefensible in an app whose privacy
        // policy promises it remembers nothing — so the menu that shows and clears
        // it has to exist. AppKit fills a submenu carrying this identifier itself.
        let recentItem = NSMenuItem(title: String(localized: "Son Kullanılanlar"),
                                    action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: String(localized: "Son Kullanılanlar"))
        recentMenu.identifier = NSUserInterfaceItemIdentifier("NSRecentDocumentsMenu")
        recentMenu.addItem(.separator())
        recentMenu.addItem(withTitle: String(localized: "Menüyü Temizle"),
                           action: #selector(NSDocumentController.clearRecentDocuments(_:)),
                           keyEquivalent: "")
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: String(localized: "Pencereyi Kapat"),
                         action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: String(localized: "Düzen"))
        editMenu.addItem(withTitle: String(localized: "Kes"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Kopyala"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Yapıştır"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: String(localized: "Tümünü Seç"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
