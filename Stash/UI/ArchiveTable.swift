import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The browser's file list, backed by AppKit rather than SwiftUI's `Table`.
///
/// A SwiftUI table cannot start a drag carrying more than one item: a session
/// begun from a multi-row selection arrives at the drop target as the single row
/// under the cursor, whatever else was selected. Pulling several files out of an
/// archive at once is a core gesture here, and `NSTableView` with
/// `NSFilePromiseProvider` is the only way to get it. The promise keeps
/// extraction lazy as before — nothing is unpacked until the drop is accepted —
/// and now reports progress while it happens.
struct ArchiveTable: NSViewRepresentable {

    var nodes: [ArchiveNode]
    @Binding var selection: Set<ArchiveNode.ID>
    /// Search results come from all over the archive, so they show their full path.
    var showsFullPath: Bool
    var archiveURL: URL
    var password: String?
    var canEdit: Bool
    var onOpen: (ArchiveNode) -> Void
    var onExtract: () -> Void
    var onDelete: () -> Void
    /// Reports drag extraction so the window can show progress and offer cancel.
    var dragReporter: DragReporter

    // MARK: - Columns

    private enum Column: String, CaseIterable {
        case name, size, date, kind

        var title: String {
            switch self {
            case .name: return String(localized: "Ad")
            case .size: return String(localized: "Boyut")
            case .date: return String(localized: "Değiştirilme")
            case .kind: return String(localized: "Tür")
            }
        }

        var width: CGFloat {
            switch self {
            case .name: return 320
            case .size: return 90
            case .date: return 150
            case .kind: return 80
            }
        }
    }

    // MARK: - View lifecycle

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.style = .inset
        table.rowHeight = 24
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        table.menu = context.coordinator.makeMenu()

        for column in Column.allCases {
            let item = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            item.title = column.title
            item.width = column.width
            item.minWidth = 60
            table.addTableColumn(item)
        }

        // Copy only, and only outside the app: dropping rows back into the table
        // would mean nothing.
        table.setDraggingSourceOperationMask(.copy, forLocal: false)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        context.coordinator.table = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.apply(self)

        guard let table = scroll.documentView as? NSTableView else { return }
        table.menu = coordinator.makeMenu()
        table.reloadData()

        // Push the selection down only when it actually differs, or every reload
        // would fight whatever the user just clicked.
        let wanted = IndexSet(nodes.enumerated()
            .filter { selection.contains($0.element.id) }
            .map(\.offset))
        if table.selectedRowIndexes != wanted {
            coordinator.isSyncing = true
            table.selectRowIndexes(wanted, byExtendingSelection: false)
            coordinator.isSyncing = false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate,
                             NSFilePromiseProviderDelegate {

        private var view: ArchiveTable
        weak var table: NSTableView?
        var isSyncing = false

        /// Promises are fulfilled here, one at a time, off the main thread.
        private let queue: OperationQueue = {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
            return queue
        }()

        init(_ view: ArchiveTable) {
            self.view = view
        }

        func apply(_ view: ArchiveTable) { self.view = view }

        private func node(at row: Int) -> ArchiveNode? {
            view.nodes.indices.contains(row) ? view.nodes[row] : nil
        }

        // MARK: Data

        func numberOfRows(in tableView: NSTableView) -> Int { view.nodes.count }

        func tableView(_ tableView: NSTableView,
                       viewFor tableColumn: NSTableColumn?,
                       row: Int) -> NSView? {
            guard let node = node(at: row),
                  let raw = tableColumn?.identifier.rawValue,
                  let column = Column(rawValue: raw) else { return nil }

            let cell = NSTableCellView()
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingMiddle
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label

            NSLayoutConstraint.activate([
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            ])

            switch column {
            case .name:
                let icon = NSImageView()
                icon.image = NSImage(systemSymbolName: node.isDirectory ? "folder.fill" : "doc",
                                     accessibilityDescription: nil)
                icon.contentTintColor = node.isDirectory ? .controlAccentColor : .secondaryLabelColor
                icon.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(icon)
                cell.imageView = icon

                label.stringValue = view.showsFullPath ? node.path : node.name
                NSLayoutConstraint.activate([
                    icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    icon.widthAnchor.constraint(equalToConstant: 16),
                    label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
                ])

                if node.isEncrypted {
                    let lock = NSImageView()
                    lock.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
                    lock.contentTintColor = .secondaryLabelColor
                    lock.translatesAutoresizingMaskIntoConstraints = false
                    cell.addSubview(lock)
                    NSLayoutConstraint.activate([
                        lock.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 4),
                        lock.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                        lock.widthAnchor.constraint(equalToConstant: 11),
                    ])
                }

            case .size:
                label.stringValue = node.isDirectory && node.size == 0 ? "—" : Format.size(node.size)
                label.textColor = .secondaryLabelColor
                label.alignment = .right
                label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize + 1,
                                                        weight: .regular)
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4).isActive = true

            case .date:
                label.stringValue = Format.date(node.modificationDate)
                label.textColor = .secondaryLabelColor
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4).isActive = true

            case .kind:
                label.stringValue = node.isDirectory
                    ? String(localized: "Klasör")
                    : (node.name as NSString).pathExtension.uppercased()
                label.textColor = .secondaryLabelColor
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4).isActive = true
            }

            return cell
        }

        // MARK: Selection and activation

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            let ids = Set(table.selectedRowIndexes.compactMap { node(at: $0)?.id })
            if ids != view.selection { view.selection = ids }
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let table, let node = node(at: table.clickedRow) else { return }
            if node.isDirectory {
                view.onOpen(node)
            } else {
                view.onExtract()
            }
        }

        @objc func extractSelection(_ sender: Any?) { view.onExtract() }
        @objc func deleteSelection(_ sender: Any?) { view.onDelete() }

        func makeMenu() -> NSMenu {
            let menu = NSMenu()
            let extractItem = NSMenuItem(title: String(localized: "Seçileni çıkar…"),
                                         action: #selector(extractSelection(_:)), keyEquivalent: "")
            extractItem.target = self
            menu.addItem(extractItem)

            let deleteItem = NSMenuItem(title: String(localized: "Sil"),
                                        action: view.canEdit ? #selector(deleteSelection(_:)) : nil,
                                        keyEquivalent: "")
            deleteItem.target = self
            menu.addItem(deleteItem)
            return menu
        }

        // MARK: Dragging

        /// Everything the promise needs, captured on the main thread at drag time.
        struct Promise {
            var entryPath: String
            var name: String
            var archiveURL: URL
            var password: String?
        }

        func tableView(_ tableView: NSTableView,
                       pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard let node = node(at: row) else { return nil }

            let type: UTType = {
                if node.isDirectory { return .folder }
                let ext = (node.name as NSString).pathExtension
                return UTType(filenameExtension: ext) ?? .data
            }()

            let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: self)
            provider.userInfo = Promise(entryPath: node.path,
                                        name: node.name,
                                        archiveURL: view.archiveURL,
                                        password: view.password)
            return provider
        }

        // MARK: Promise fulfilment

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider,
                                 fileNameForType fileType: String) -> String {
            (filePromiseProvider.userInfo as? Promise)?.name ?? String(localized: "dosya")
        }

        func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
            queue
        }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider,
                                 writePromiseTo url: URL,
                                 completionHandler: @escaping (Error?) -> Void) {
            guard let promise = filePromiseProvider.userInfo as? Promise else {
                completionHandler(ArchiveError.readFailed(String(localized: "sürükleme bilgisi kayıp")))
                return
            }

            let reporter = view.dragReporter
            let token = reporter.begin(promise.name)

            do {
                let scratch = try ArchiveScratch.makeDirectory()
                defer { try? FileManager.default.removeItem(at: scratch) }

                try ArchiveReader.extract(url: promise.archiveURL,
                                          paths: [promise.entryPath],
                                          to: scratch,
                                          password: promise.password,
                                          cancellation: token) { progress in
                    reporter.report(progress)
                }

                let produced = scratch.appendingPathComponent(promise.entryPath)
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: produced, to: url)
                reporter.finish()
                completionHandler(nil)
            } catch {
                reporter.finish()
                completionHandler(error)
            }
        }
    }
}

/// Carries drag extraction back to the window that started it.
///
/// Promises are fulfilled off the main thread and one drag of several rows means
/// several calls, so the reporter counts them: the progress sheet appears on the
/// first and closes after the last. Before this, dragging a large file out showed
/// nothing at all and could not be stopped — the drop target simply waited.
final class DragReporter: @unchecked Sendable {

    private let lock = NSLock()
    private var active = 0
    private var token = ArchiveCancellation()
    private weak var document: ArchiveDocument?

    init(document: ArchiveDocument?) {
        self.document = document
    }

    /// Announces one promise and hands back the token that cancels the whole drag.
    func begin(_ name: String) -> ArchiveCancellation {
        lock.lock()
        // A fresh token per drag, shared by every promise in it.
        if active == 0 { token = ArchiveCancellation() }
        active += 1
        let current = token
        let first = active == 1
        lock.unlock()

        if first {
            Task { @MainActor [weak document] in
                document?.beginDragActivity(name, cancellation: current)
            }
        }
        return current
    }

    func report(_ progress: ArchiveProgress) {
        Task { @MainActor [weak document] in
            document?.updateDragActivity(progress)
        }
    }

    func finish() {
        lock.lock()
        active = max(0, active - 1)
        let done = active == 0
        lock.unlock()

        if done {
            Task { @MainActor [weak document] in
                document?.endDragActivity()
            }
        }
    }
}
