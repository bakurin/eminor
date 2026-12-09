import ArgumentParser
import EMinorCore

struct NotePinCommand: NotesCommand {
    static let configuration = CommandConfiguration(
        commandName: "pin",
        abstract: "Pin a note so the switcher lists it first.",
        discussion: "A note that is already pinned is not written."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let root = try NotesRoot.resolve(global, context: context, output: output)
        _ = try await NoteEdit.apply(to: ref, in: root, context: context, output: output) {
            (document: inout NoteDocument) throws(NoteEditError) in
            try document.setPinned(true)
        }
        return .success
    }
}
