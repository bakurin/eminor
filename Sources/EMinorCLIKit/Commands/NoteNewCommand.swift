import ArgumentParser
import EMinorCore

struct NoteNewCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "new",
        abstract: "Create a note and print its id.",
        discussion: "The body is empty unless --stdin is given. No other note is read."
    )

    @Option(
        help: ArgumentHelp(
            "Start the note with this title as a heading, unless the body already starts with one.",
            valueName: "title"
        )
    )
    var title: String?

    @Option(help: ArgumentHelp("Create the note in this folder; it is created when missing.", valueName: "folder"))
    var folder = ""

    @Option(
        name: .customLong("tag"),
        help: ArgumentHelp("Give the note this tag; repeat for several tags.", valueName: "tag")
    )
    var tags: [String] = []

    @Flag(name: .customLong("stdin"), help: "Read the body from standard input.")
    var readsStandardInput = false

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        if let title, title.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) {
            throw CLIError.usage("--title must be a single line; remove the line breaks from it")
        }
        let parsedTags = try TagArgument.parse(tags)
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let input = readsStandardInput ? try StandardInput.text(in: context) : ""
        let body = title.map { NoteBody.withTitle($0, body: input) } ?? input
        let store = root.makeStore(context: context)
        let note: LoadedNote
        do throws(StoreError) {
            note = try await store.create(body: body, folder: FolderArgument.normalized(folder), tags: parsedTags)
        } catch {
            throw CLIError(error)
        }
        if output.isJSON {
            output.writeJSON(try await NoteJSON.describing(note.path, in: store).jsonValue)
            return .success
        }
        guard let id = note.document.metadata.id else {
            preconditionFailure("A created note always has an id")
        }
        output.writeLine(id.description)
        return .success
    }
}
