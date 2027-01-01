import Cocoa
import FinderSync

/// Adds Stash's actions to Finder's right-click menu.
///
/// The extension deliberately does no archiving work of its own: it is sandboxed,
/// short-lived, and killed by Finder at will. It only decides which actions make
/// sense for the selection and hands them to the main app.
final class FinderSync: FIFinderSync {

    private let mainAppBundleID = "com.mfk.Stash"

    override init() {
        super.init()
        // Finder only offers the menu inside directories we claim. Claiming the
        // volume roots covers everything the user can actually see.
        FIFinderSyncController.default().directoryURLs = Set(watchedRoots())
    }

    private func watchedRoots() -> [URL] {
        var roots = [URL(fileURLWithPath: "/")]
        if let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                              options: [.skipHiddenVolumes]) {
            roots.append(contentsOf: volumes)
        }
        return roots
    }

    // MARK: - Menu

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        // Only the menu for selected items. Finder also asks for a menu when the
        // click lands on a folder's empty space, where the selection is empty and
        // every answer we could give is an empty submenu with our name on it.
        let menu = NSMenu(title: "Stash")
        guard menuKind == .contextualMenuForItems else { return menu }

        let selection = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !selection.isEmpty else { return menu }

        let archives = selection.filter(ArchiveDetection.isArchive)
        let allArchives = archives.count == selection.count

        if allArchives {
            add(to: menu, title: String(localized: "Stash ile aç"), action: #selector(openInStash(_:)))
            add(to: menu,
                title: archives.count == 1
                    ? String(localized: "Buraya çıkar")
                    : String(localized: "Her birini kendi klasörüne çıkar"),
                action: #selector(extractHere(_:)))
            menu.addItem(.separator())
        }

        let label = selection.count == 1
            ? String(localized: "\"\(selection[0].lastPathComponent)\" dosyasını sıkıştır…")
            : String(localized: "\(selection.count) öğeyi sıkıştır…")
        add(to: menu, title: label, action: #selector(compress(_:)))
        add(to: menu, title: String(localized: "Şifreli ZIP olarak sıkıştır…"), action: #selector(compressEncrypted(_:)))

        return menu
    }

    private func add(to menu: NSMenu, title: String, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func openInStash(_ sender: AnyObject?) { send(.open) }
    @objc private func extractHere(_ sender: AnyObject?) { send(.extractHere) }
    @objc private func compress(_ sender: AnyObject?) { send(.compress) }
    @objc private func compressEncrypted(_ sender: AnyObject?) { send(.compressEncrypted) }

    /// Delivers the command to the main app, launching it when necessary.
    private func send(_ action: StashCommand.Action) {
        let selection = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !selection.isEmpty else { return }

        let command = StashCommand(action: action, paths: selection.map(\.path))

        if let running = NSRunningApplication
            .runningApplications(withBundleIdentifier: mainAppBundleID)
            .first {
            // Already up: a notification reaches it without disturbing its windows.
            DistributedNotificationCenter.default().postNotificationName(
                StashCommand.notificationName,
                object: nil,
                userInfo: command.userInfo,
                deliverImmediately: true
            )
            running.activate()
            return
        }

        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: mainAppBundleID) else {
            return
        }
        // Not running: the same payload rides in on the launch arguments, which
        // avoids the race where a notification is posted before anyone listens.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = command.launchArguments
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
    }
}
