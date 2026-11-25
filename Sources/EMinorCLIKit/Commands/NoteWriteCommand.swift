import ArgumentParser
import EMinorCore

struct NoteWriteCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "write",
        abstract: "Replace a note's body with standard input.",
        discussion: "The frontmatter is kept. A body equal to the current one leaves the note unchanged."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Flag(name: .customLong("stdin"), help: "Read the new body from standard input; required.")
    var readsStandardInput = false

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        guard readsStandardInput else {
            throw CLIError.usage("note write reads the new body from standard input; add --stdin")
        }
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let body = try StandardInput.text(in: context)
        _ = try await NoteEdit.apply(to: ref, in: root, context: context, output: output) { document in
            document.body = body
        }
        return .success
    }
}
