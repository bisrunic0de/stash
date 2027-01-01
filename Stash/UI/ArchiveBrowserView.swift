import SwiftUI
import UniformTypeIdentifiers

/// The window Keka doesn't have: browse an archive's contents without extracting it.
struct ArchiveBrowserView: View {
    @Bindable var document: ArchiveDocument
    /// Closes the window this view lives in. Supplied by `WindowManager`, because
    /// a sheet makes `NSApp.keyWindow` the sheet itself, not the document window.
    var onClose: () -> Void = {}

    @State private var errorMessage: String?

    /// One reporter for the whole window. Built here rather than in `body` so a
    /// redraw mid-drag cannot swap it out from under the files being written.
    @State private var dragReporter = DragReporter()
    @State private var prompt: PasswordPrompt?

    /// A password request, whatever raised it.
    ///
    /// Opening an archive and extracting from one both need a password, but they
    /// need different things afterwards — one reloads, the other resumes the
    /// interrupted operation — so each request carries its own continuation.
    private struct PasswordPrompt: Identifiable {
        let id = UUID()
        var isRetry: Bool
        var submit: (String) -> Void
        var cancel: () -> Void
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .frame(minWidth: 640, minHeight: 400)
        .navigationTitle(document.title)
        .navigationSubtitle(subtitle)
        .toolbar { toolbarItems }
        .task {
            dragReporter.attach(to: document)
            if document.state == .idle { await loadArchive() }
        }
        .sheet(item: $prompt) { request in
            PasswordSheet(archiveName: document.title, isRetry: request.isRetry,
                          onSubmit: request.submit, onCancel: request.cancel)
        }
        .sheet(item: activityBinding) { activity in
            ProgressOverlay(activity: activity) { document.cancelActivity() }
        }
        .alert("Hata", isPresented: errorBinding) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers)
            return true
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch document.state {
        case .idle, .loading:
            ProgressView("Arşiv okunuyor…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ContentUnavailableView {
                Label("Arşiv açılamadı", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Yeniden dene") { Task { await document.load() } }
            }

        case .needsPassword:
            ContentUnavailableView("Parola bekleniyor",
                                   systemImage: "lock.fill",
                                   description: Text("Arşivi görüntülemek için parolayı girin."))

        case .ready:
            breadcrumbBar
            Divider()
            fileTable
            Divider()
            statusBar
        }
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 4) {
            Button {
                document.navigateUp()
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(document.currentDirectory?.parent == nil)
            .help("Üst klasör")

            ForEach(Array(document.breadcrumb.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Button(index == 0 ? document.title : node.name) {
                    document.navigate(to: node)
                }
                .buttonStyle(.borderless)
                .fontWeight(index == document.breadcrumb.count - 1 ? .semibold : .regular)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var fileTable: some View {
        ArchiveTable(nodes: document.rows,
                     contentVersion: document.rowsVersion,
                     selection: $document.selection,
                     showsFullPath: !document.searchText.isEmpty,
                     archiveURL: document.contentURL,
                     password: document.contentPassword,
                     canEdit: document.canEdit,
                     onOpen: { document.open($0) },
                     onExtract: { extract(onlySelection: true) },
                     onDelete: { perform { try await document.removeSelection() } },
                     onDropFiles: { urls, folder in
                         perform { try await document.addFiles(urls, into: folder) }
                     },
                     dragReporter: dragReporter)
            .searchable(text: $document.searchText, prompt: "Arşiv içinde ara")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if let listing = document.listing {
                Text("\(listing.fileCount) dosya")
                Text(Format.size(listing.totalUncompressedSize))
                if let ratio = Format.ratio(original: listing.totalUncompressedSize,
                                            compressed: document.archiveByteSize) {
                    Text("\(ratio) kazanç")
                }
                Spacer()
                Text(listing.formatName)
                if listing.isEncrypted {
                    Label("Şifreli", systemImage: "lock.fill")
                }
                if document.isWrapped {
                    Label("Adlar gizli", systemImage: "eye.slash.fill")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        // Every button carries a `.help`, because a toolbar of icons is a row of
        // guesses without one. The two extraction icons were `arrow.down.doc` and
        // its `.fill` variant, which are the same drawing at a glance; one square
        // against a stack of squares reads as "this one" against "all of them".
        ToolbarItemGroup {
            Button {
                extract(onlySelection: false)
            } label: {
                Label("Tümünü çıkar", systemImage: "square.and.arrow.down.on.square")
            }
            .help("Arşivin tamamını seçeceğiniz bir klasöre çıkarır")

            Button {
                extract(onlySelection: true)
            } label: {
                Label("Seçileni çıkar", systemImage: "square.and.arrow.down")
            }
            .help("Yalnızca seçtiğiniz dosya ve klasörleri çıkarır")
            .disabled(document.selection.isEmpty)

            Button {
                addFiles()
            } label: {
                Label("Ekle", systemImage: "plus")
            }
            .help("Arşive dosya veya klasör ekler")
            .disabled(!document.canEdit)

            Button {
                perform { try await document.removeSelection() }
            } label: {
                Label("Sil", systemImage: "trash")
            }
            .help("Seçtiklerinizi arşivden siler")
            .disabled(document.selection.isEmpty || !document.canEdit)

            Button {
                perform { try await document.testIntegrity() }
            } label: {
                Label("Doğrula", systemImage: "checkmark.seal")
            }
            .help("Her dosyayı açarak arşivin bozuk olup olmadığını sınar")
        }

        ToolbarItem(placement: .primaryAction) {
            LanguagePicker()
        }
    }

    private var subtitle: String {
        guard let listing = document.listing else { return "" }
        return "\(listing.fileCount) dosya · \(Format.size(listing.totalUncompressedSize))"
    }

    // MARK: - Actions

    private func extract(onlySelection: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Çıkar")
        panel.message = String(localized: "Dosyaların çıkarılacağı klasörü seçin")
        panel.directoryURL = document.url.deletingLastPathComponent()

        guard panel.runModal() == .OK, let destination = panel.url else { return }

        // One resolver per extraction, so "apply to all" is remembered across the
        // whole run — and across a password retry, which re-runs the same work.
        let resolver = ConflictResolver(archiveName: document.title)
        perform {
            try await document.extract(to: destination,
                                       onlySelection: onlySelection,
                                       onConflict: { resolver.resolve($0) })
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Ekle")

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        perform { try await document.addFiles(panel.urls) }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? Data,
                   let resolved = URL(dataRepresentation: url, relativeTo: nil) {
                    urls.append(resolved)
                }
            }
            guard !urls.isEmpty else { return }
            perform { try await document.addFiles(urls) }
        }
    }

    /// Runs an async document operation, surfacing failures in an alert.
    private func perform(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
            } catch ArchiveError.cancelled {
                // Cancelling is a normal outcome, not something to report.
            } catch let error as ArchiveError where error == .passwordRequired
                        || error == .wrongPassword || error == .wrongPasswordOrDamaged {
                // Formats that leave filenames readable — ZIP above all — open and
                // browse without a password and only need one to unpack. Asking
                // here and resuming beats an error the user can do nothing about.
                prompt = PasswordPrompt(
                    isRetry: error != .passwordRequired,
                    submit: { password in
                        prompt = nil
                        document.password = password
                        perform(work)
                    },
                    cancel: { prompt = nil }
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Opening

    private func loadArchive() async {
        await document.load()
        requestPasswordIfNeeded()
    }

    /// Raises the prompt when the archive cannot even be listed unread — 7z and
    /// RAR5 encrypt their headers, so nothing at all is visible until unlocked.
    private func requestPasswordIfNeeded() {
        guard case .needsPassword(let isRetry) = document.state else { return }
        prompt = PasswordPrompt(
            isRetry: isRetry,
            submit: { password in
                prompt = nil
                Task {
                    await document.submit(password: password)
                    requestPasswordIfNeeded()
                }
            },
            cancel: {
                prompt = nil
                document.declinePassword()
                onClose()
            }
        )
    }

    // MARK: - Sheet plumbing

    private var activityBinding: Binding<ArchiveDocument.Activity?> {
        Binding(get: { document.activity },
                set: { if $0 == nil { document.cancelActivity() } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }
}

/// Hover text for the toolbar, applied to AppKit's items directly.
///
/// SwiftUI's `.help` never reaches `NSToolbarItem.toolTip` — measured, not
/// assumed — so a toolbar built in SwiftUI has no hover text at all unless it is
/// put there afterwards. The buttons keep their `.help` as well, since that is
/// what feeds VoiceOver.
enum ToolbarHelp {
    /// Keyed by the label SwiftUI gives each item, so it follows the language.
    static var table: [String: String] {
        [
            String(localized: "Tümünü çıkar"): String(localized: "Arşivin tamamını seçeceğiniz bir klasöre çıkarır"),
            String(localized: "Seçileni çıkar"): String(localized: "Yalnızca seçtiğiniz dosya ve klasörleri çıkarır"),
            String(localized: "Ekle"): String(localized: "Arşive dosya veya klasör ekler"),
            String(localized: "Sil"): String(localized: "Seçtiklerinizi arşivden siler"),
            String(localized: "Doğrula"): String(localized: "Her dosyayı açarak arşivin bozuk olup olmadığını sınar"),
            String(localized: "Dil"): String(localized: "Arayüz dilini seçer"),
        ]
    }
}

extension ArchiveDocument.Activity: Identifiable {
    var id: String { title }
}
