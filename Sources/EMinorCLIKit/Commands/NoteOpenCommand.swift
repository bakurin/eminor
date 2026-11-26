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

    @OptionGroup var control: ControlOptions

    func controlCommand() -> ControlCommand {
        .noteOpen(ref: ref)
    }
}
