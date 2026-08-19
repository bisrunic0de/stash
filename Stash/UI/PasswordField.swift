import SwiftUI

/// A password field with a reveal toggle.
///
/// Swapping `SecureField` for `TextField` drops keyboard focus, so the field
/// takes a `FocusState` binding from its owner and restores focus itself after
/// the swap. Without that the caret jumps out of the field on every toggle.
struct PasswordField<Field: Hashable>: View {
    let title: String
    @Binding var text: String
    @Binding var isRevealed: Bool

    var focus: FocusState<Field?>.Binding
    let field: Field

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if isRevealed {
                    TextField(title, text: $text)
                } else {
                    SecureField(title, text: $text)
                }
            }
            .focused(focus, equals: field)
            .textFieldStyle(.roundedBorder)

            Button {
                isRevealed.toggle()
                // The swap tears down one field and builds the other; focus has
                // to be reapplied once that has happened.
                DispatchQueue.main.async { focus.wrappedValue = field }
            } label: {
                Image(systemName: isRevealed ? "eye.slash.fill" : "eye.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help(isRevealed ? "Parolayı gizle" : "Parolayı göster")
            .accessibilityLabel(isRevealed ? "Parolayı gizle" : "Parolayı göster")
        }
    }
}
