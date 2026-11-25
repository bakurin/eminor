import ArgumentParser
import EMinorCore

struct NoteAppendCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "append",
        abstract: "Append text to the end of a note's body.",
        discussion: """
            Give the text as an argument or with --stdin. A line break is added first when the body does not end \
            with one. Put text that starts with '-' after '--' (eminor note append inbox -- "- buy milk"), and \
            quote text with '#', which shells read as a comment.
            """
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Argument(help: ArgumentHelp("The text to append.", valueName: "text"))
    var text: String?

    @Flag(name: .customLong("stdin"), help: "Read the text from standard input.")
    var readsStandardInput = false

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        guard (text == nil) == readsStandardInput else {
            throw CLIError.usage("give the text either as an argument or with --stdin, not both or neither")
        }
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let appended = if let text { text } else { try StandardInput.text(in: context) }
        _ = try await NoteEdit.apply(to: ref, in: root, context: context, output: output) { document in
            document.appendToBody(appended)
        }
        return .success
    }
}
