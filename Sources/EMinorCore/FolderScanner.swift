import Foundation

// Walks a notes root and lists every note file. Dot-prefixed names are skipped and never descended into, which keeps
// `.trash`, `.git` and our temporary files out; symbolic links are never followed, so the walk stays inside the root
// and cannot loop. The root itself must be given with its symbolic links resolved
struct FolderScanner: Sendable {
    let root: URL

    // Throws `StoreError` or `CancellationError`. Paths are sorted
    func scan() throws -> [NotePath] {
        try FileOperations.checkRoot(root)
        var paths: [NotePath] = []
        try scan(root, components: [], into: &paths)
        return paths.sorted()
    }

    private func scan(_ folder: URL, components: [String], into paths: inout [NotePath]) throws {
        try Task.checkCancellation()
        for name in try FileOperations.entryNames(in: folder) where name.utf8.first != UInt8(ascii: ".") {
            let entry = folder.appending(component: name, directoryHint: .notDirectory)
            switch try FileOperations.entryType(entry) {
            case .typeDirectory:
                try scan(entry, components: components + [name], into: &paths)
            case .typeRegular:
                // A regular file whose name breaks the note filename rules is not a note
                if let path = try? NotePath(folder: components.joined(separator: "/"), filename: name) {
                    paths.append(path)
                }
            default:
                continue
            }
        }
    }
}
