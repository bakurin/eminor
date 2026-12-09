import ArgumentParser
import EMinorCore

struct NoteUnpinCommand: NotesCommand {
    static let configuration = CommandConfiguration(
        commandName: "unpin",
        abstract: "Remove a note's pin.",
        discussion: "A note that is not pinned is not written."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let root = try NotesRoot.resolve(global, context: context, output: output)
        _ = try await NoteEdit.apply(to: ref, in: root, context: context, output: output) {
            (document: inout NoteDocument) throws(NoteEditError) in
            try document.setPinned(false)
        }
        return .success
    }
}
