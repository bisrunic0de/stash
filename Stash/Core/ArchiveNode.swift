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
    ///
    /// Iterative, like `propagateSizes`: the tree's depth is whatever an archive
    /// file says it is, and a recursive walk would turn a deliberately nested
    /// archive into a stack overflow.
    private func sortAllChildren() {
        var stack = [self]
        while let node = stack.popLast() {
            node.children.sort { a, b in
                if a.isDirectory != b.isDirectory { return a.isDirectory }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            stack.append(contentsOf: node.children.lazy.filter(\.isDirectory))
        }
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
        root.sortAllChildren()
        return root
    }

    /// Folder sizes are the sum of their contents; libarchive doesn't report them.
    ///
    /// Deliberately not recursive. Depth here comes straight from an untrusted
    /// file, and an archive nested a few thousand directories deep would overflow
    /// the stack — a crash an attacker picks, which is a poor way to meet one.
    private func propagateSizes() {
        // Parents are appended before their descendants, so walking the list
        // backwards visits every child before the folder that contains it.
        var order: [ArchiveNode] = []
        var stack = [self]
        while let node = stack.popLast() {
            guard node.isDirectory else { continue }
            order.append(node)
            stack.append(contentsOf: node.children.lazy.filter(\.isDirectory))
        }
        for node in order.reversed() {
            node.size = node.children.reduce(0) { $0 + $1.size }
        }
    }
}
