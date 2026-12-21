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

    @Flag(name: .customLong("visual"), help: "Open the note in Visual mode.")
    var opensInVisual = false

    @Flag(name: .customLong("markdown"), help: "Open the note in Markdown mode.")
    var opensInMarkdown = false

    // Hidden aliases of --visual and --markdown for the retired mode names (D75)
    @Flag(name: .customLong("preview"), help: .hidden)
    var opensInPreview = false

    @Flag(name: .customLong("edit"), help: .hidden)
    var opensInEdit = false

    @OptionGroup var control: ControlOptions

    func controlCommand() throws(CLIError) -> ControlCommand {
        let visual = opensInVisual || opensInPreview
        let markdown = opensInMarkdown || opensInEdit
        if visual && markdown {
            throw CLIError.usage("--visual and --markdown cannot be used together; give one of them")
        }
        let mode: NoteOpenMode?
        switch (visual, markdown) {
        case (true, _): mode = .visual
        case (_, true): mode = .markdown
        case (false, false): mode = nil
        }
        return .noteOpen(ref: ref, mode: mode)
    }
}
