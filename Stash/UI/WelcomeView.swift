import SwiftUI
import UniformTypeIdentifiers

/// The window shown when Stash launches with nothing to work on.
struct WelcomeView: View {
    var onOpenArchive: ([URL]) -> Void
    var onCompress: ([URL]) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                LanguagePicker()
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
            VStack(spacing: 8) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                Text("Stash")
                    .font(.largeTitle.weight(.semibold))
                Text("Arşiv aç, içinde gez, sıkıştır, şifrele.")
                    .foregroundStyle(.secondary)
            }

            dropZone

            HStack(spacing: 12) {
                Button("Arşiv aç…", action: chooseArchive)
                Button("Dosya sıkıştır…", action: chooseFilesToCompress)
            }
            .controlSize(.large)
        }
        .padding(40)
        .frame(minWidth: 520, minHeight: 460)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted, perform: handleDrop)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 14)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .foregroundStyle(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isTargeted ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.clear))
            )
            .frame(height: 160)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle")
                        .font(.title)
                    Text("Buraya dosya bırakın")
                        .font(.headline)
                    Text("Arşiv bırakırsanız açılır, başka bir şey bırakırsanız sıkıştırılır.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
    }

    // MARK: - Actions

    private func chooseArchive() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Aç")
        if panel.runModal() == .OK { onOpenArchive(panel.urls) }
    }

    private func chooseFilesToCompress() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Seç")
        if panel.runModal() == .OK, !panel.urls.isEmpty { onCompress(panel.urls) }
    }

    /// Archives open; everything else becomes the input to a new archive.
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                guard let data = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { continue }
                urls.append(url)
            }
            guard !urls.isEmpty else { return }

            let archives = urls.filter(ArchiveDetection.isArchive)
            if archives.count == urls.count {
                onOpenArchive(archives)
            } else {
                onCompress(urls)
            }
        }
        return true
    }
}
