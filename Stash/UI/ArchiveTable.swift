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
    /// Changes only when `nodes` becomes a different list. A redraw alone is not
    /// a reason to rebuild the table, and redraws arrive at progress speed.
    var contentVersion: Int
    @Binding var selection: Set<ArchiveNode.ID>
    /// Search results come from all over the archive, so they show their full path.
    var showsFullPath: Bool
    var archiveURL: URL
    var password: String?
    var canEdit: Bool
    var onOpen: (ArchiveNode) -> Void
    var onExtract: () -> Void
    var onDelete: () -> Void
    /// Files dropped onto the list. A folder row means "inside that folder"; a
    /// drop anywhere else means the folder currently being shown.
    var onDropFiles: ([URL], ArchiveNode?) -> Void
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
        // The other direction: files from Finder land in the archive, and landing
        // them on a folder row puts them inside it.
        table.registerForDraggedTypes([.fileURL])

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

        // Reloading throws away every row view and rebuilds it. Doing that on
        // each redraw meant rebuilding the whole table many times a second for
        // the duration of any operation, because progress updates redraw.
        if coordinator.adopt(contentVersion: contentVersion) {
            table.reloadData()
        }
        if coordinator.adopt(canEdit: canEdit) {
            table.menu = coordinator.makeMenu()
        }

        // Push the selection down only when it actually differs, or every reload
        // would fight whatever the user just clicked.
        guard coordinator.adopt(selection: selection) else { return }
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

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate,
                             NSFilePromiseProviderDelegate {

        private var view: ArchiveTable
        weak var table: NSTableView?
        var isSyncing = false

        private var shownVersion: Int?
        private var shownCanEdit: Bool?
        private var shownSelection: Set<ArchiveNode.ID>?

        /// Each of these answers "is this actually new?", so the expensive part
        /// runs on change rather than on every redraw.
        func adopt(contentVersion: Int) -> Bool {
            guard shownVersion != contentVersion else { return false }
            shownVersion = contentVersion
            return true
        }

        func adopt(canEdit: Bool) -> Bool {
            guard shownCanEdit != canEdit else { return false }
            shownCanEdit = canEdit
            return true
        }

        func adopt(selection: Set<ArchiveNode.ID>) -> Bool {
            guard shownSelection != selection else { return false }
            shownSelection = selection
            return true
        }

        init(_ view: ArchiveTable) {
            self.view = view
        }

        func apply(_ view: ArchiveTable) { self.view = view }

        private func node(at row: Int) -> ArchiveNode? {
            view.nodes.indices.contains(row) ? view.nodes[row] : nil
        }

        // MARK: Data

        func numberOfRows(in tableView: NSTableView) -> Int { view.nodes.count }

        /// A name cell keeps its lock badge around and hides it, so the whole cell
        /// can be reused for a row that does not need one.
        final class NameCell: NSTableCellView {
            let lock = NSImageView()
        }

        func tableView(_ tableView: NSTableView,
                       viewFor tableColumn: NSTableColumn?,
                       row: Int) -> NSView? {
            guard let node = node(at: row),
                  let raw = tableColumn?.identifier.rawValue,
                  let column = Column(rawValue: raw) else { return nil }

            // Reuse is the whole point of NSTableView. Building a fresh cell with
            // fresh subviews and fresh Auto Layout constraints for every row on
            // every pass — which is what this did — allocates thousands of views
            // for one scroll through a large archive.
            let identifier = NSUserInterfaceItemIdentifier(raw)

            switch column {
            case .name:
                let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NameCell)
                    ?? makeNameCell(identifier: identifier)
                cell.imageView?.image = NSImage(systemSymbolName: node.isDirectory ? "folder.fill" : "doc",
                                                accessibilityDescription: nil)
                cell.imageView?.contentTintColor = node.isDirectory ? .controlAccentColor : .secondaryLabelColor
                cell.textField?.stringValue = view.showsFullPath ? node.path : node.name
                cell.lock.isHidden = !node.isEncrypted
                return cell

            case .size, .date, .kind:
                let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView)
                    ?? makeTextCell(identifier: identifier, column: column)
                cell.textField?.stringValue = text(for: node, in: column)
                return cell
            }
        }

        private func text(for node: ArchiveNode, in column: Column) -> String {
            switch column {
            case .name: return node.name
            case .size: return node.isDirectory && node.size == 0 ? "—" : Format.size(node.size)
            case .date: return Format.date(node.modificationDate)
            case .kind:
                return node.isDirectory
                    ? String(localized: "Klasör")
                    : (node.name as NSString).pathExtension.uppercased()
            }
        }

        private func makeLabel() -> NSTextField {
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingMiddle
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
            label.translatesAutoresizingMaskIntoConstraints = false
            return label
        }

        private func makeNameCell(identifier: NSUserInterfaceItemIdentifier) -> NameCell {
            let cell = NameCell()
            cell.identifier = identifier

            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            cell.imageView = icon

            let label = makeLabel()
            cell.addSubview(label)
            cell.textField = label

            cell.lock.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
            cell.lock.contentTintColor = .secondaryLabelColor
            cell.lock.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(cell.lock)

            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),

                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

                cell.lock.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 4),
                cell.lock.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                cell.lock.widthAnchor.constraint(equalToConstant: 11),
                cell.lock.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            ])
            return cell
        }

        private func makeTextCell(identifier: NSUserInterfaceItemIdentifier,
                                  column: Column) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = identifier

            let label = makeLabel()
            label.textColor = .secondaryLabelColor
            if column == .size {
                label.alignment = .right
                label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize + 1,
                                                        weight: .regular)
            }
            cell.addSubview(label)
            cell.textField = label

            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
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
            /// Carried along rather than read back off the view: the promise is
            /// fulfilled on a background queue, where the view is out of reach.
            var reporter: DragReporter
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
                                        password: view.password,
                                        reporter: view.dragReporter)
            return provider
        }

        // MARK: Accepting drops

        func tableView(_ tableView: NSTableView,
                       validateDrop info: NSDraggingInfo,
                       proposedRow row: Int,
                       proposedDropOperation dropOperation: NSTableView.DropOperation)
        -> NSDragOperation {
            guard view.canEdit, info.draggingSource == nil else { return [] }

            // Landing between two rows means nothing in an archive — there is no
            // order to insert into — so those drops are redirected to the folder
            // as a whole.
            if dropOperation == .on, let node = node(at: row), node.isDirectory {
                return .copy
            }
            tableView.setDropRow(-1, dropOperation: .on)
            return .copy
        }

        func tableView(_ tableView: NSTableView,
                       acceptDrop info: NSDraggingInfo,
                       row: Int,
                       dropOperation: NSTableView.DropOperation) -> Bool {
            let urls = info.draggingPasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            guard !urls.isEmpty else { return false }

            let destination = dropOperation == .on ? node(at: row) : nil
            view.onDropFiles(urls, destination?.isDirectory == true ? destination : nil)
            return true
        }

        // MARK: Promise fulfilment

        nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider,
                                             fileNameForType fileType: String) -> String {
            (filePromiseProvider.userInfo as? Promise)?.name ?? String(localized: "dosya")
        }

        nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
            promiseQueue
        }

        nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider,
                                             writePromiseTo url: URL,
                                             completionHandler: @escaping (Error?) -> Void) {
            guard let promise = filePromiseProvider.userInfo as? Promise else {
                completionHandler(ArchiveError.readFailed(String(localized: "sürükleme bilgisi kayıp")))
                return
            }

            let reporter = promise.reporter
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
                // The drop target names this path, so writing there is expected —
                // but deleting first and then moving leaves a hole if the move
                // fails. `replaceItemAt` only replaces once the new file is ready.
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: produced)
                } else {
                    try FileManager.default.moveItem(at: produced, to: url)
                }
                reporter.finish()
                completionHandler(nil)
            } catch {
                reporter.finish()
                completionHandler(error)
            }
        }
    }
}

/// Promises are fulfilled here, one at a time, off the main thread.
///
/// A plain global because the queue has to be reachable from the promise
/// callbacks, which run outside the main actor by design.
private let promiseQueue: OperationQueue = {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    queue.qualityOfService = .userInitiated
    return queue
}()

/// Carries drag extraction back to the window that started it.
///
/// Promises are fulfilled off the main thread and one drag of several rows means
/// several calls, so the reporter counts them: the progress sheet appears on the
/// first and closes after the last. Before this, dragging a large file out showed
/// nothing at all and could not be stopped — the drop target simply waited.
///
/// One instance has to serve a whole drag. It used to be built inline in the
/// view's body, which meant the first file's own progress update redrew the view
/// and replaced the reporter underneath the drag: the second file then counted
/// against a fresh object with a fresh cancellation token, so the sheet closed
/// after one file and Cancel only stopped whichever file was being written.
final class DragReporter: @unchecked Sendable {

    private let lock = NSLock()
    private var active = 0
    private var token = ArchiveCancellation()
    private weak var document: ArchiveDocument?

    /// Latest progress not yet shown, and whether a hop to the main actor is
    /// already on its way to show it.
    private var pending: ArchiveProgress?
    private var hopScheduled = false

    @MainActor
    func attach(to document: ArchiveDocument) {
        lock.lock()
        self.document = document
        lock.unlock()
    }

    private var currentDocument: ArchiveDocument? {
        lock.lock(); defer { lock.unlock() }
        return document
    }

    /// Announces one promise and hands back the token that cancels the whole drag.
    func begin(_ name: String) -> ArchiveCancellation {
        lock.lock()
        // A fresh token per drag, shared by every promise in it.
        if active == 0 { token = ArchiveCancellation() }
        active += 1
        let current = token
        let first = active == 1
        let target = document
        lock.unlock()

        if first {
            Task { @MainActor in
                target?.beginDragActivity(name, cancellation: current)
            }
        }
        return current
    }

    /// Coalesces progress instead of forwarding every report.
    ///
    /// `ArchiveReader` calls back once per data block — measured at roughly
    /// twenty thousand times a second. A `Task` per call floods the main actor
    /// with work it cannot use, and because those tasks are not ordered the bar
    /// could even move backwards. At most one hop is ever in flight; it shows
    /// whatever the newest value is when it lands.
    func report(_ progress: ArchiveProgress) {
        lock.lock()
        pending = progress
        let needsHop = !hopScheduled
        if needsHop { hopScheduled = true }
        lock.unlock()

        guard needsHop else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            // `withLock` rather than lock/unlock: holding a lock across an
            // awaited boundary is what the scoped form exists to prevent, and
            // the manual pair is an error under the Swift 6 language mode.
            let (latest, target) = lock.withLock { () -> (ArchiveProgress?, ArchiveDocument?) in
                let value = self.pending
                self.pending = nil
                self.hopScheduled = false
                return (value, self.document)
            }
            if let latest { target?.updateDragActivity(latest) }
        }
    }

    func finish() {
        lock.lock()
        active = max(0, active - 1)
        let done = active == 0
        let target = document
        lock.unlock()

        if done {
            Task { @MainActor in
                target?.endDragActivity()
            }
        }
    }
}
