import AppKit

/// The interface language, when the user wants one other than the system's.
///
/// macOS can already pin a single app to a single language — System Settings ›
/// General › Language & Region › Applications — and Stash appears there because
/// it ships both localizations. But only someone who knows that setting exists
/// will ever find it, and a Turkish speaker on an English Mac is exactly the
/// person this product is for. So the choice lives in the app's own menu too.
///
/// Foundation resolves a bundle's localizations once, at launch, from
/// `AppleLanguages`. A change therefore takes effect on the next run, and the app
/// offers to restart itself rather than pretending the menu did something.
enum AppLanguage: String, CaseIterable {
    case system
    case turkish = "tr"
    case english = "en"

    /// Every OS lists a language in its own language, so these two are not
    /// translated — the English column carries the same words on purpose.
    var title: String {
        switch self {
        case .system:  return String(localized: "Sistem dili")
        case .turkish: return String(localized: "Türkçe")
        case .english: return String(localized: "English")
        }
    }

    private static let key = "AppleLanguages"

    /// What the app will use on its next launch.
    static var current: AppLanguage {
        guard let codes = UserDefaults.standard.array(forKey: key) as? [String],
              let first = codes.first else { return .system }
        // Region-qualified codes such as `tr-TR` still mean Turkish.
        return AppLanguage(rawValue: String(first.prefix(2))) ?? .system
    }

    /// Removing the key hands the decision back to the system, which is different
    /// from writing the system's current language into it — that would freeze
    /// today's answer forever.
    static func select(_ language: AppLanguage) {
        switch language {
        case .system:
            UserDefaults.standard.removeObject(forKey: key)
        case .turkish, .english:
            UserDefaults.standard.set([language.rawValue], forKey: key)
        }
    }

    /// Applies a choice and offers the restart it needs.
    ///
    /// Shared by the menu bar and the toolbar so the two cannot drift apart: one
    /// place decides what changing the language means.
    @MainActor
    static func choose(_ language: AppLanguage) {
        guard language != current else { return }
        select(language)

        let alert = NSAlert()
        alert.messageText = String(localized: "Dil değişikliği yeniden başlatınca geçerli olur")
        alert.informativeText = String(localized: "Açık pencereler kapanır. Stash'i şimdi yeniden başlatmak ister misiniz?")
        alert.addButton(withTitle: String(localized: "Şimdi yeniden başlat"))
        alert.addButton(withTitle: String(localized: "Sonra"))
        if alert.runModal() == .alertFirstButtonReturn {
            relaunch()
        }
    }

    /// Starts a fresh copy and stands down once it is up.
    ///
    /// Only once it is up. Quitting regardless of the result — which is what this
    /// did — turns a failed relaunch into a vanished app, with the user's open
    /// windows gone and nothing to show for it.
    static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                           configuration: configuration) { application, _ in
            Task { @MainActor in
                guard application != nil else {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Stash yeniden başlatılamadı")
                    alert.informativeText = String(localized: "Dil seçiminiz kaydedildi ve Stash'i bir dahaki açışınızda geçerli olacak.")
                    alert.runModal()
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }
}
