import AppKit

/// Asks the user what to do about files that are already there.
///
/// Extraction runs on a worker thread, so these calls block that thread while the
/// alert is answered on the main one. The window stays responsive because the
/// main actor is suspended awaiting the operation, not blocked by it.
final class ConflictResolver: @unchecked Sendable {

    private let archiveName: String
    private let lock = NSLock()
    /// Set once the user ticks "apply to all", so a thousand-file archive asks once.
    private var remembered: ConflictResolution?

    init(archiveName: String) {
        self.archiveName = archiveName
    }

    /// Called by `ArchiveReader` for every entry whose target already exists.
    func resolve(_ url: URL) -> ConflictResolution {
        lock.lock()
        if let remembered {
            lock.unlock()
            return remembered
        }
        lock.unlock()

        let answer = Self.onMainThread { Self.ask(about: url, archiveName: self.archiveName) }

        if answer.applyToAll {
            lock.lock()
            remembered = answer.resolution
            lock.unlock()
        }
        return answer.resolution
    }

    // MARK: - Alerts

    private struct Answer {
        var resolution: ConflictResolution
        var applyToAll: Bool
    }

    @MainActor
    private static func ask(about url: URL, archiveName: String) -> Answer {
        let alert = NSAlert()
        alert.messageText = String(localized: "\"\(url.lastPathComponent)\" zaten var")
        alert.informativeText = String(localized: "Bu dosya hedef klasörde zaten bulunuyor. \(archiveName) arşivindeki kopyayla ne yapılsın?")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "İkisini de tut"))
        alert.addButton(withTitle: String(localized: "Üzerine yaz"))
        alert.addButton(withTitle: String(localized: "Atla"))

        let applyToAll = NSButton(checkboxWithTitle: String(localized: "Aynısını kalan dosyalara da uygula"),
                                  target: nil,
                                  action: nil)
        alert.accessoryView = applyToAll

        let resolution: ConflictResolution
        switch alert.runModal() {
        case .alertSecondButtonReturn: resolution = .overwrite
        case .alertThirdButtonReturn:  resolution = .skip
        default:                       resolution = .keepBoth
        }
        return Answer(resolution: resolution, applyToAll: applyToAll.state == .on)
    }

    /// What to do when the archive the user is about to create already exists.
    enum DestinationChoice {
        case replace
        case keepBoth
        case cancel
    }

    static func askAboutExistingArchive(at url: URL) -> DestinationChoice {
        onMainThread {
            let alert = NSAlert()
            alert.messageText = String(localized: "\"\(url.lastPathComponent)\" zaten var")
            alert.informativeText = String(localized: "Bu klasörde aynı adlı bir dosya bulunuyor.")
            alert.alertStyle = .warning
            alert.addButton(withTitle: String(localized: "İkisini de tut"))
            alert.addButton(withTitle: String(localized: "Değiştir"))
            alert.addButton(withTitle: String(localized: "Vazgeç"))

            switch alert.runModal() {
            case .alertSecondButtonReturn: return DestinationChoice.replace
            case .alertThirdButtonReturn:  return DestinationChoice.cancel
            default:                       return DestinationChoice.keepBoth
            }
        }
    }

    /// Runs `work` on the main thread, from whichever thread called in.
    ///
    /// `assumeIsolated` is the honest spelling of what the dispatch already
    /// guarantees: by the time the closure runs it is on the main thread. Without
    /// it every `NSAlert` line below is a concurrency violation the compiler has
    /// to take on faith — forty warnings today, and forty errors under the Swift 6
    /// language mode.
    private static func onMainThread<T: Sendable>(_ work: @escaping @MainActor () -> T) -> T {
        if Thread.isMainThread { return MainActor.assumeIsolated { work() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { work() } }
    }
}
