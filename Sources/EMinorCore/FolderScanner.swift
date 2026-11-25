import Foundation

// Walks a notes root and lists every note file. Dot-prefixed folders are never descended into and dot-prefixed files
// are never notes, which keeps `.trash`, `.git` and our temporary files out; symbolic links are never followed, so the
// walk stays inside the root and cannot loop. The root itself must be given with its symbolic links resolved
struct FolderScanner: Sendable {
    let root: URL

    // Throws `StoreError` or `CancellationError`. Paths are sorted
    func scan() throws -> [NotePath] {
        var paths: [NotePath] = []
        try walk(includingDotNames: { _ in false }) { components, name in
            // A regular file whose name breaks the note filename rules is not a note
            if let path = try? NotePath(folder: components.joined(separator: "/"), filename: name) {
                paths.append(path)
            }
        }
        return paths.sorted()
    }

    // Visits every regular file in the folders the scan descends into, with the root-relative components of its folder.
    // Dot-prefixed entries that `isIncluded` rejects are skipped before their attributes are read, so one that cannot be
    // inspected never fails the walk
    private func walk(
        includingDotNames isIncluded: (String) -> Bool,
        _ visit: (_ components: [String], _ name: String) -> Void
    ) throws {
        try FileOperations.checkRoot(root)
        try walk(root, components: [], includingDotNames: isIncluded, visit)
    }

    private func walk(
        _ folder: URL,
        components: [String],
        includingDotNames isIncluded: (String) -> Bool,
        _ visit: (_ components: [String], _ name: String) -> Void
    ) throws {
        try Task.checkCancellation()
        for name in try FileOperations.entryNames(in: folder) where !isDotName(name) || isIncluded(name) {
            let entry = folder.appending(component: name, directoryHint: .notDirectory)
            switch try FileOperations.entryType(entry) {
            case .typeDirectory where !isDotName(name):
                try walk(entry, components: components + [name], includingDotNames: isIncluded, visit)
            case .typeRegular:
                visit(components, name)
            default:
                continue
            }
        }
    }

    private func isDotName(_ name: String) -> Bool {
        name.utf8.first == UInt8(ascii: ".")
    }
}
