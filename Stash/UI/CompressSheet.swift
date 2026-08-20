import SwiftUI

/// Options for creating a new archive from a set of files.
struct CompressSheet: View {
    let sources: [URL]
    /// Focus the password field immediately (the "encrypted" Finder action).
    var startEncrypted: Bool = false
    var onCompress: (CompressionRequest) -> Void
    var onCancel: () -> Void

    @State private var archiveName: String = ""
    @State private var format: ArchiveFormat = .zip
    @State private var level: CompressionLevel = .normal
    @State private var usePassword = false
    @State private var hideNames = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isRevealed = false

    @FocusState private var focusedField: Field?

    private enum Field { case password, confirmation }

    /// A visible password needs no confirmation: the second field only ever
    /// existed to catch a typo in something the user could not read back.
    private var needsConfirmation: Bool { !isRevealed }

    private var passwordsMatch: Bool { !needsConfirmation || password == confirmation }

    private var canCompress: Bool {
        guard !archiveName.isEmpty else { return false }
        guard usePassword else { return true }
        return !password.isEmpty && passwordsMatch
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            Form {
                TextField("Arşiv adı", text: $archiveName)

                Picker("Biçim", selection: $format) {
                    ForEach(ArchiveFormat.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .onChange(of: format) { _, newValue in
                    if !newValue.supportsEncryption { usePassword = false }
                }

                Text(format.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Sıkıştırma", selection: $level) {
                    ForEach(CompressionLevel.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }

                Section {
                    Toggle("Parola ile şifrele (AES-256)", isOn: $usePassword)
                        .disabled(!format.supportsEncryption)

                    if !format.supportsEncryption {
                        Text("\(format.displayName) yazarken şifreleme desteklemiyor. Şifreli arşiv için ZIP seçin.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if usePassword {
                        PasswordField(title: "Parola",
                                      text: $password,
                                      isRevealed: $isRevealed,
                                      focus: $focusedField,
                                      field: .password)

                        if needsConfirmation {
                            SecureField("Parola (tekrar)", text: $confirmation)
                                .textFieldStyle(.roundedBorder)
                                .focused($focusedField, equals: .confirmation)
                        }

                        if needsConfirmation && !confirmation.isEmpty && !passwordsMatch {
                            Label("Parolalar eşleşmiyor.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        Text("Parolayı kaybederseniz arşiv geri getirilemez. Stash parolayı hiçbir yere kaydetmez.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Toggle("Dosya adlarını da gizle", isOn: $hideNames)

                        Text(hideNames
                             ? "Her şey tek bir dosyaya sarılır: parolası olmayan biri hiçbir dosya adını göremez. Karşılığında bu arşivde içinde gezinme ve tek dosya çıkarma çalışmaz."
                             : "Parola yalnızca içeriği korur; dosya adları ve boyutları parolasız da görünür.")
                            .font(.caption)
                            .foregroundStyle(hideNames ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Sıkıştır", action: compress)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCompress)
            }
        }
        .padding(20)
        // A grouped Form has no intrinsic height of its own; without an explicit
        // one the whole sheet collapses to a few rows tall.
        .frame(width: 460, height: 560)
        .onAppear(perform: configureDefaults)
        .onChange(of: usePassword) { _, enabled in
            // Hiding names without a password protects nothing, so the option
            // cannot outlive the password it depends on.
            if !enabled { hideNames = false }
        }
        .onChange(of: isRevealed) { _, revealed in
            // Hiding again does not put the user back where they started: they
            // have already read the password, so carry it into the confirmation
            // rather than making them retype what they just verified.
            if !revealed { confirmation = password }
        }
    }

    private var header: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Arşiv oluştur").font(.headline)
                Text(sources.count == 1
                     ? sources[0].lastPathComponent
                     : String(localized: "\(sources.count) öğe"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "shippingbox.fill")
                .font(.title)
                .foregroundStyle(.tint)
        }
    }

    private func configureDefaults() {
        // A single item lends its own name; a mixed selection takes the folder's.
        if sources.count == 1 {
            archiveName = sources[0].deletingPathExtension().lastPathComponent
        } else {
            archiveName = sources.first?.deletingLastPathComponent().lastPathComponent
                ?? String(localized: "Arşiv")
        }
        if startEncrypted {
            usePassword = true
            focusedField = .password
        }
    }

    private func compress() {
        let directory = sources.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        var destination = directory.appendingPathComponent("\(Self.sanitized(archiveName)).\(format.fileExtension)")

        // Writing over whatever happens to carry this name is the user's call, not
        // ours — and it used to be made for them, silently.
        if FileManager.default.fileExists(atPath: destination.path) {
            switch ConflictResolver.askAboutExistingArchive(at: destination) {
            case .replace:  break
            case .keepBoth: destination = destination.nonConflictingURL
            case .cancel:   return
            }
        }

        onCompress(CompressionRequest(sources: sources,
                                      destination: destination,
                                      format: format,
                                      level: level,
                                      password: usePassword ? password : nil,
                                      hidesFileNames: usePassword && hideNames))
    }
}

extension CompressSheet {
    /// Keeps a typed archive name from turning into a path.
    ///
    /// A name containing `/` would otherwise aim the archive at another folder, or
    /// fail outright; a leading dot would hide it from Finder.
    static func sanitized(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "." })
        return cleaned.isEmpty ? String(localized: "Arşiv") : String(cleaned)
    }
}

/// Everything needed to run one compression job.
struct CompressionRequest {
    var sources: [URL]
    var destination: URL
    var format: ArchiveFormat
    var level: CompressionLevel
    var password: String?
    /// Wrap everything in one inner archive so no file name is readable without
    /// the password. Only meaningful together with `password`.
    var hidesFileNames: Bool = false
}
