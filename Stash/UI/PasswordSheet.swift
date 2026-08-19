import SwiftUI

/// Prompts for an archive password. The value lives only as long as the window.
struct PasswordSheet: View {
    let archiveName: String
    let isRetry: Bool
    var onSubmit: (String) -> Void
    var onCancel: () -> Void

    @State private var password = ""
    @State private var isRevealed = false
    @FocusState private var focusedField: Field?

    private enum Field { case password }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bu arşiv şifreli")
                        .font(.headline)
                    Text(archiveName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "lock.fill")
                    .font(.title)
                    .foregroundStyle(.tint)
            }

            PasswordField(title: "Parola",
                          text: $password,
                          isRevealed: $isRevealed,
                          focus: $focusedField,
                          field: .password)
                .onSubmit { submit() }

            if isRetry {
                Label("Parola yanlış, tekrar deneyin.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Aç", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { focusedField = .password }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        onSubmit(password)
    }
}
