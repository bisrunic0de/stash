import Foundation

/// A node in the browsable tree the UI shows.
///
/// Archives are a flat list of paths; some formats omit directory entries
/// entirely. `ArchiveNode.tree(from:)` reconstructs the folder hierarchy so the
/// browser can behave like Finder — which is precisely the thing Keka does not do.
final class ArchiveNode: Identifiable, Hashable {
    let id = UUID()
    let name: String
    /// Full path inside the archive. Empty for the synthetic root.
    let path: String
    let isDirectory: Bool
    var size: Int64
    var modificationDate: Date?
    var isEncrypted: Bool
    private(set) var children: [ArchiveNode]

    weak var parent: ArchiveNode?

    init(name: String,
         path: String,
         isDirectory: Bool,
         size: Int64 = 0,
         modificationDate: Date? = nil,
         isEncrypted: Bool = false,
         children: [ArchiveNode] = []) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modificationDate = modificationDate
        self.isEncrypted = isEncrypted
        self.children = children
    }

    static func == (lhs: ArchiveNode, rhs: ArchiveNode) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Directories first, then case-insensitive by name — Finder's ordering.
    private func sortChildren() {
        children.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        children.forEach { $0.sortChildren() }
    }

    /// Every leaf path under this node, for "extract selection".
    var descendantPaths: [String] {
        if !isDirectory { return [path] }
        return children.flatMap(\.descendantPaths)
    }

    /// Builds the folder hierarchy from a flat entry list.
    static func tree(from entries: [ArchiveEntryInfo]) -> ArchiveNode {
        let root = ArchiveNode(name: "/", path: "", isDirectory: true)
        var directories: [String: ArchiveNode] = ["": root]

        /// Walks down from the root, creating missing intermediate folders.
        func directory(for components: ArraySlice<String>) -> ArchiveNode {
            var node = root
            var prefix = ""
            for component in components {
                prefix = prefix.isEmpty ? component : "\(prefix)/\(component)"
                if let existing = directories[prefix] {
                    node = existing
                } else {
                    let child = ArchiveNode(name: component, path: prefix, isDirectory: true)
                    child.parent = node
                    node.children.append(child)
                    directories[prefix] = child
                    node = child
                }
            }
            return node
        }

        for entry in entries {
            let components = entry.path
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)
            guard !components.isEmpty else { continue }

            if entry.isDirectory {
                let node = directory(for: components[...])
                node.modificationDate = entry.modificationDate
            } else {
                let parent = directory(for: components.dropLast())
                let leaf = ArchiveNode(name: components[components.count - 1],
                                       path: entry.path,
                                       isDirectory: false,
                                       size: entry.size,
                                       modificationDate: entry.modificationDate,
                                       isEncrypted: entry.isEncrypted)
                leaf.parent = parent
                parent.children.append(leaf)
            }
        }

        root.propagateSizes()
        root.sortChildren()
        return root
    }

    /// Folder sizes are the sum of their contents; libarchive doesn't report them.
    @discardableResult
    private func propagateSizes() -> Int64 {
        guard isDirectory else { return size }
        size = children.reduce(0) { $0 + $1.propagateSizes() }
        return size
    }
}
