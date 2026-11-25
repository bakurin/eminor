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
        let requestedTarget = try targetPath.map { (path) throws(CLIError) in try Self.notePath(path) }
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
        let before = await store.summary(at: source)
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
        output.writeJSON(await Self.describing(moved, before: before, in: store).jsonValue)
        return .success
    }

    private static func notePath(_ path: String) throws(CLIError) -> NotePath {
        do throws(StoreError) {
            return try NotePath(withOptionalExtension: path)
        } catch {
            throw CLIError(error)
        }
    }

    // The note is moved already, so a summary the index lost after the move is not worth failing the command
    private static func describing(_ moved: NotePath, before: NoteSummary?, in store: FolderStore) async -> NoteJSON {
        if let summary = await store.summary(at: moved) {
            return NoteJSON(summary: summary)
        }
        guard let before else {
            return NoteJSON(path: moved, document: NoteDocument(text: ""))
        }
        var description = NoteJSON(summary: before)
        description.path = moved
        return description
    }
}
