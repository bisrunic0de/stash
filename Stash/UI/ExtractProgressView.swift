import SwiftUI

/// The window behind Finder's "Extract here", which has no browser to show progress in.
///
/// Without it the action ran completely silently: no indication that anything was
/// happening and no way to stop a multi-gigabyte extraction once it started.
struct ExtractProgressView: View {
    @Bindable var document: ArchiveDocument
    var onCancel: () -> Void

    var body: some View {
        ProgressOverlay(activity: document.activity ?? .starting, onCancel: onCancel)
    }
}

extension ArchiveDocument.Activity {
    /// Shown for the moment between the window appearing and the first progress report.
    static let starting = ArchiveDocument.Activity(title: String(localized: "Çıkarılıyor"),
                                                  detail: "",
                                                  fraction: 0,
                                                  isIndeterminate: true)
}
