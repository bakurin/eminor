import ArgumentParser
import EMinorCore

struct NoteMoveCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "mv",
        abstract: "Rename a note or move it to another folder, and print its new path.",
        discussion: "Give exactly one of --to and --folder. The note keeps its id, and no other note is replaced."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Option(
        name: .customLong("to"),
        help: ArgumentHelp(
            "The new path relative to the notes folder, such as work/plan; '.md' is optional.",
            valueName: "path"
        )
    )
    var targetPath: String?

    @Option(
        help: ArgumentHelp(
            "Move the note into this folder, keeping its filename; the folder is created when missing.",
            valueName: "folder"
        )
    )
    var folder: String?

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        guard (targetPath == nil) != (folder == nil) else {
            throw CLIError.usage("give either --to or --folder, not both or neither")
        }
        // Checked before the notes folder is looked up, so an invalid path is reported first
        let requestedTarget: NotePath?
        do throws(StoreError) {
            requestedTarget = try targetPath.map { (path) throws(StoreError) in
                try NotePath(withOptionalExtension: path)
            }
        } catch {
            throw CLIError(error)
        }
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let source = try await NoteRef.resolve(ref, in: store)
        let target: NotePath
        if let requestedTarget {
            target = requestedTarget
        } else {
            do throws(StoreError) {
                target = try NotePath(folder: FolderArgument.normalized(folder ?? ""), filename: source.filename)
            } catch {
                throw CLIError(error)
            }
        }
        let moved: NotePath
        do throws(StoreError) {
            moved = try await store.move(source, to: target)
        } catch {
            throw CLIError(error)
        }
        guard output.isJSON else {
            output.writeLine(moved.description)
            return .success
        }
        output.writeJSON(try await NoteJSON.describing(moved, in: store).jsonValue)
        return .success
    }
}
