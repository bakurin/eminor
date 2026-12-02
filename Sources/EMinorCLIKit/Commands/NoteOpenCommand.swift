import ArgumentParser
import EMinorCore

struct NoteOpenCommand: AppCommand {
    static let configuration = CommandConfiguration(
        commandName: "open",
        abstract: "Show the panel with a note.",
        discussion: "The app resolves the reference, so it must match a note in the folder the app uses."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Flag(name: .customLong("edit"), help: "Open the note in Edit mode.")
    var opensInEdit = false

    @Flag(name: .customLong("preview"), help: "Open the note in Preview mode.")
    var opensInPreview = false

    @OptionGroup var control: ControlOptions

    func controlCommand() throws(CLIError) -> ControlCommand {
        if opensInEdit && opensInPreview {
            throw CLIError.usage("--edit and --preview cannot be used together; give one of them")
        }
        let mode: NoteOpenMode?
        switch (opensInEdit, opensInPreview) {
        case (true, _):
            mode = .edit
        case (_, true):
            mode = .preview
        default:
            mode = nil
        }
        return .noteOpen(ref: ref, mode: mode)
    }
}
