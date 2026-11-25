import ArgumentParser
import EMinorCore

struct NoteTagCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "tag",
        abstract: "Print, add or remove a note's tags.",
        discussion: "Without options, prints the note's tags. Otherwise prints the tags after the change."
    )

    @Argument(help: NoteRef.help)
    var ref: String

    @Option(
        name: .customLong("add"),
        help: ArgumentHelp("Add this tag; repeat for several tags.", valueName: "tag")
    )
    var addedTags: [String] = []

    @Option(
        name: .customLong("remove"),
        help: ArgumentHelp("Remove this tag; repeat for several tags.", valueName: "tag")
    )
    var removedTags: [String] = []

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let adding = try TagArgument.parse(addedTags)
        let removing = try TagArgument.parse(removedTags)
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let isChanging = !adding.isEmpty || !removing.isEmpty
        let note = try await NoteEdit.apply(to: ref, in: root, context: context, output: output) {
            (document: inout NoteDocument) throws(NoteEditError) in
            // Printing the tags must work on any note, so only a change needs editable frontmatter
            guard isChanging else {
                return
            }
            try document.updateTags(adding: adding, removing: removing)
        }
        if !output.isJSON {
            for tag in note.document.metadata.tags {
                output.writeLine(tag.name)
            }
        }
        return .success
    }
}
