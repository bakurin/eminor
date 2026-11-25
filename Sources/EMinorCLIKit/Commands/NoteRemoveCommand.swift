import ArgumentParser
import EMinorCore

struct NoteRemoveCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Move notes to the trash and print where each one went.",
        discussion: """
            Notes go to .trash/ in the notes folder, keeping their folder. Every ref is checked first: when one \
            does not match a note, nothing is moved.
            """
    )

    @Argument(
        help: ArgumentHelp(
            "The notes: ids, id suffixes of at least 4 characters, or paths relative to the notes folder.",
            valueName: "ref"
        )
    )
    var refs: [String] = []

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        guard !refs.isEmpty else {
            throw CLIError.usage("give at least one note to remove")
        }
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        var paths: [NotePath] = []
        for ref in refs {
            let path = try await NoteRef.resolve(ref, in: store)
            if !paths.contains(path) {
                paths.append(path)
            }
        }
        var trashed: [TrashedNote] = []
        for path in paths {
            do throws(StoreError) {
                let trashURL = try await store.trash(path)
                trashed.append(TrashedNote(path: path, trashPath: root.relativePath(of: trashURL)))
            } catch {
                var failure = CLIError(error)
                failure.trashed = trashed
                throw failure
            }
        }
        if output.isJSON {
            output.writeJSON(.array(trashed.map(\.jsonValue)))
        } else {
            for note in trashed {
                output.writeLine(note.trashPath)
            }
        }
        return .success
    }
}
