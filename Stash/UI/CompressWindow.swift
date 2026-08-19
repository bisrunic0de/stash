import SwiftUI

/// Hosts the compression flow: options first, then progress, then reveal.
struct CompressWindow: View {
    let sources: [URL]
    var startEncrypted: Bool
    var onClose: () -> Void

    @State private var runner = CompressionRunner()

    var body: some View {
        Group {
            if let activity = runner.activity {
                ProgressOverlay(activity: activity) { runner.cancel() }
            } else {
                CompressSheet(sources: sources, startEncrypted: startEncrypted) { request in
                    Task {
                        await runner.run(request)
                        if let finished = runner.finishedURL {
                            NSWorkspace.shared.activateFileViewerSelecting([finished])
                            onClose()
                        } else if runner.errorMessage == nil {
                            onClose()   // cancelled
                        }
                    }
                } onCancel: {
                    onClose()
                }
            }
        }
        .alert("Sıkıştırma başarısız",
               isPresented: Binding(get: { runner.errorMessage != nil },
                                    set: { if !$0 { runner.clearError() } })) {
            Button("Tamam", role: .cancel) { runner.clearError() }
        } message: {
            Text(runner.errorMessage ?? "")
        }
    }
}
