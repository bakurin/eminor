import ArgumentParser
import EMinorCore

struct NoteCatCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "cat",
        abstract: "Print a note's body.",
        discussion: "Line breaks are printed as LF and no final line break is added."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Flag(name: .customLong("raw"), help: "Print the whole file as it is, including its frontmatter.")
    var printsRawFile = false

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let note = try await NoteRef.load(ref, in: store)
        guard output.isJSON else {
            output.write(printsRawFile ? note.document.serialized() : note.document.body)
            return .success
        }
        var object = try await NoteJSON.describing(note.path, in: store).object
        object["body"] = .string(note.document.body)
        if printsRawFile {
            object["raw"] = .string(note.document.serialized())
        }
        output.writeJSON(.object(object))
        return .success
    }
}
