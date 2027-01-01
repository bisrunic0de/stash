import SwiftUI

/// The language control that sits in the toolbar.
///
/// The same choice is in the menu bar, but a menu bar item is only found by
/// someone who thinks to look there — and the person most likely to need this is
/// a Turkish speaker facing an English window, who has no reason to assume the
/// app can be switched at all. So it is also on the surface, where it is visible
/// without knowing it exists.
struct LanguagePicker: View {

    /// Re-read after each choice so the checkmark follows the user even when they
    /// postpone the restart.
    @State private var current = AppLanguage.current

    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases, id: \.self) { language in
                Button {
                    AppLanguage.choose(language)
                    current = AppLanguage.current
                } label: {
                    if language == current {
                        Label(language.title, systemImage: "checkmark")
                    } else {
                        Text(language.title)
                    }
                }
            }
        } label: {
            Label("Dil", systemImage: "globe")
        }
        .help("Arayüz dilini seçer")
    }
}
