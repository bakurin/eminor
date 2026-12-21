import ArgumentParser
import EMinorCore

struct NoteNewCommand: NotesCommand {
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

    @Flag(name: .customLong("open"), help: "Also open the note in the app.")
    var opensInApp = false

    @Option(
        name: .customLong("socket"),
        help: ArgumentHelp("The app's control socket, with --open; overrides EMINOR_SOCKET.", valueName: "path")
    )
    var socket: String?

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        if let title, title.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) {
            throw CLIError.usage("--title must be a single line; remove the line breaks from it")
        }
        if socket != nil && !opensInApp {
            throw CLIError.usage("--socket needs --open")
        }
        let parsedTags = try TagArgument.parse(tags)
        let controlSocket = opensInApp ? try ControlSocket.resolve(socket: socket, context: context) : nil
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
        guard let id = note.document.metadata.id else {
            preconditionFailure("A created note always has an id")
        }
        if controlSocket != nil || output.isJSON {
            let description = try await NoteJSON.describing(note.path, in: store)
            if let controlSocket {
                try await open(id, described: description, socket: controlSocket, context: context)
            }
            if output.isJSON {
                output.writeJSON(description.jsonValue)
                return .success
            }
        }
        output.writeLine(id.description)
        return .success
    }

    // The note is already on disk, so a failed open reports it along with the error
    private func open(
        _ id: NoteID,
        described: NoteJSON,
        socket: ControlSocket,
        context: CLIContext
    ) async throws(CLIError) {
        do {
            let command = ControlCommand.noteOpen(ref: id.description, mode: .markdown)
            _ = try await AppConnection.send(command, socket: socket, context: context)
        } catch {
            var failure = CLIError(
                code: error.code,
                message: "created note \(id) but could not open it: \(error.message)"
            )
            failure.note = described
            throw failure
        }
    }
}
