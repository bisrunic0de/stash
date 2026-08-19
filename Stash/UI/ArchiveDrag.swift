import AppKit
import UniformTypeIdentifiers

/// Lets a row be dragged out of the archive straight into Finder.
///
/// This is the WinRAR gesture Keka never had: grab a file inside the archive and
/// drop it on the Desktop. Extraction is lazy — nothing is written until the drop
/// target actually asks for the file, and then only the dragged entry (or folder
/// subtree) is unpacked, not the whole archive.
enum ArchiveDrag {

    /// Builds a drag item for `node`. Called on the main actor; it captures the
    /// few values the background extraction needs so it never touches the
    /// `@MainActor` document from another thread.
    static func itemProvider(for node: ArchiveNode,
                             archiveURL: URL,
                             password: String?) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = node.name

        let typeIdentifier: String = {
            if node.isDirectory { return UTType.folder.identifier }
            let ext = (node.name as NSString).pathExtension
            return UTType(filenameExtension: ext)?.identifier ?? UTType.data.identifier
        }()

        // The paths to pull out: a single file, or a whole folder subtree.
        let paths: Set<String> = [node.path]

        provider.registerFileRepresentation(forTypeIdentifier: typeIdentifier,
                                            fileOptions: [],
                                            visibility: .all) { completion in
            // Runs off the main thread when the drop is accepted.
            do {
                let scratch = try FileManager.default.url(
                    for: .itemReplacementDirectory,
                    in: .userDomainMask,
                    appropriateFor: archiveURL,
                    create: true)

                try ArchiveReader.extract(url: archiveURL,
                                          paths: paths,
                                          to: scratch,
                                          password: password)

                // The extracted item sits at scratch + the entry's own path.
                let extracted = scratch.appendingPathComponent(node.path)
                completion(extracted, false, nil)
            } catch {
                completion(nil, false, error)
            }
            return nil
        }
        return provider
    }
}
