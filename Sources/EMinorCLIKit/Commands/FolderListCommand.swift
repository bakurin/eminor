import ArgumentParser
import EMinorCore

struct FolderListCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List the folders that contain notes, with the number of notes directly in each."
    )

    @OptionGroup var global: GlobalOptions

    private struct FolderCount {
        // As spelled on disk, `""` for the root
        var folder: String
        var count: Int
    }

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let counts = Self.counts(of: await store.summaries())
        if output.isJSON {
            output.writeJSON(
                .array(
                    counts.map { .object(["folder": .string($0.folder), "count": .integer(Int64($0.count))]) }
                )
            )
        } else {
            for entry in counts {
                output.writeLine("\(entry.count)  \(entry.folder.isEmpty ? "." : entry.folder)")
            }
        }
        return .success
    }

    // Folders compare by bytes, as note paths do, so names that differ only in normalisation stay apart
    private static func counts(of summaries: [NoteSummary]) -> [FolderCount] {
        let folders = summaries.map(\.path.folder).sorted(by: precedes)
        var counts: [FolderCount] = []
        for folder in folders {
            if let last = counts.indices.last, counts[last].folder.utf8.elementsEqual(folder.utf8) {
                counts[last].count += 1
            } else {
                counts.append(FolderCount(folder: folder, count: 1))
            }
        }
        return counts
    }

    // `/` sorts before every other byte, so a folder's subfolders follow it directly: `work`, `work/clients`,
    // `work-old`
    private static func precedes(_ lhs: String, _ rhs: String) -> Bool {
        let separator = UInt8(ascii: "/")
        func key(_ byte: UInt8) -> UInt16 {
            byte == separator ? 0 : UInt16(byte) + 1
        }
        return lhs.utf8.lazy.map(key).lexicographicallyPrecedes(rhs.utf8.lazy.map(key))
    }
}
