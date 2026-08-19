import SwiftUI

/// Modal progress for extraction, compression and integrity checks.
struct ProgressOverlay: View {
    let activity: ArchiveDocument.Activity
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(activity.title)
                .font(.headline)

            if activity.isIndeterminate {
                ProgressView()
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: activity.fraction)
                    .progressViewStyle(.linear)
            }

            Text(activity.detail.isEmpty ? " " : activity.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack {
                Spacer()
                Button("İptal", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
