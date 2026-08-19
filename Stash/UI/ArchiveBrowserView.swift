import SwiftUI
import UniformTypeIdentifiers

/// The window Keka doesn't have: browse an archive's contents without extracting it.
struct ArchiveBrowserView: View {
    @Bindable var document: ArchiveDocument
    /// Closes the window this view lives in. Supplied by `WindowManager`, because
    /// a sheet makes `NSApp.keyWindow` the sheet itself, not the document window.
    var onClose: () -> Void = {}

    @State private var searchText = ""
    @State private var errorMessage: String?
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
        .task { if document.state == .idle { await loadArchive() } }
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
        Table(rows, selection: $document.selection) {
            TableColumn("Ad") { node in
                HStack(spacing: 6) {
                    Image(systemName: icon(for: node))
                        .foregroundStyle(node.isDirectory ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    Text(searchText.isEmpty ? node.name : node.path)
                        .lineLimit(1)
                    if node.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDrag {
                    ArchiveDrag.itemProvider(for: node,
                                             archiveURL: document.url,
                                             password: document.password)
                }
            }
            .width(min: 220, ideal: 320)

            TableColumn("Boyut") { node in
                Text(node.isDirectory && node.size == 0 ? "—" : Format.size(node.size))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(90)

            TableColumn("Değiştirilme") { node in
                Text(Format.date(node.modificationDate))
                    .foregroundStyle(.secondary)
            }
            .width(150)

            TableColumn("Tür") { node in
                Text(node.isDirectory ? "Klasör" : (node.name as NSString).pathExtension.uppercased())
                    .foregroundStyle(.secondary)
            }
            .width(80)
        }
        .contextMenu(forSelectionType: ArchiveNode.ID.self) { _ in
            Button("Seçileni çıkar…") { extract(onlySelection: true) }
            Button("Sil", role: .destructive) { perform { try await document.removeSelection() } }
        } primaryAction: { ids in
            guard let id = ids.first,
                  let node = rows.first(where: { $0.id == id }) else { return }
            if node.isDirectory {
                document.open(node)
            } else {
                extract(onlySelection: true)
            }
        }
        .searchable(text: $searchText, prompt: "Arşiv içinde ara")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if let listing = document.listing {
                Text("\(listing.fileCount) dosya")
                Text(Format.size(listing.totalUncompressedSize))
                if let ratio = Format.ratio(original: listing.totalUncompressedSize,
                                            compressed: archiveFileSize ?? 0) {
                    Text("\(ratio) kazanç")
                }
                Spacer()
                Text(listing.formatName)
                if listing.isEncrypted {
                    Label("Şifreli", systemImage: "lock.fill")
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
        ToolbarItemGroup {
            Button {
                extract(onlySelection: false)
            } label: {
                Label("Tümünü çıkar", systemImage: "arrow.down.doc")
            }
            .help("Arşivin tamamını bir klasöre çıkar")

            Button {
                extract(onlySelection: true)
            } label: {
                Label("Seçileni çıkar", systemImage: "arrow.down.doc.fill")
            }
            .disabled(document.selection.isEmpty)

            Button {
                addFiles()
            } label: {
                Label("Ekle", systemImage: "plus")
            }
            .help("Arşive dosya ekle")

            Button {
                perform { try await document.removeSelection() }
            } label: {
                Label("Sil", systemImage: "trash")
            }
            .disabled(document.selection.isEmpty)

            Button {
                perform { try await document.testIntegrity() }
            } label: {
                Label("Doğrula", systemImage: "checkmark.seal")
            }
            .help("Her dosyayı açarak arşivin bozuk olup olmadığını sınar")
        }
    }

    // MARK: - Rows

    /// Current folder's children, or every matching entry when searching.
    private var rows: [ArchiveNode] {
        guard !searchText.isEmpty else { return document.visibleChildren }
        guard let root = document.root else { return [] }

        var matches: [ArchiveNode] = []
        var stack = root.children
        while let node = stack.popLast() {
            if node.name.localizedCaseInsensitiveContains(searchText) {
                matches.append(node)
            }
            stack.append(contentsOf: node.children)
        }
        return matches.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private var archiveFileSize: Int64? {
        try? document.url.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
    }

    private func icon(for node: ArchiveNode) -> String {
        node.isDirectory ? "folder.fill" : "doc"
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
        panel.prompt = "Çıkar"
        panel.message = "Dosyaların çıkarılacağı klasörü seçin"
        panel.directoryURL = document.url.deletingLastPathComponent()

        guard panel.runModal() == .OK, let destination = panel.url else { return }

        // One resolver per extraction, so "apply to all" is remembered across the
        // whole run — and across a password retry, which re-runs the same work.
        let resolver = ConflictResolver(archiveName: document.title)
        perform {
            try await document.extract(to: destination,
                                       onlySelection: onlySelection,
                                       onConflict: resolver.resolve)
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Ekle"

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
            } catch let error as ArchiveError where error == .passwordRequired || error == .wrongPassword {
                // Formats that leave filenames readable — ZIP above all — open and
                // browse without a password and only need one to unpack. Asking
                // here and resuming beats an error the user can do nothing about.
                prompt = PasswordPrompt(
                    isRetry: error == .wrongPassword,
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

extension ArchiveDocument.Activity: Identifiable {
    var id: String { title }
}
