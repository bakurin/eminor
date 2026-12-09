import ArgumentParser

struct NoteCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "note",
        abstract: "Create, read, change and remove notes.",
        subcommands: [
            NoteListCommand.self, NoteNewCommand.self, NoteCatCommand.self, NoteAppendCommand.self,
            NoteWriteCommand.self, NoteTagCommand.self, NotePinCommand.self, NoteUnpinCommand.self,
            NoteMoveCommand.self, NoteRemoveCommand.self,
            NoteOpenCommand.self,
        ]
    )
}
