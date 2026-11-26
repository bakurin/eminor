import ArgumentParser

struct RootCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "eminor",
        abstract: "Quick markdown notes from the command line.",
        version: EMinorVersion.current,
        subcommands: [
            NoteCommand.self,
            PanelCommand.self,
            SearchCommand.self,
            FolderCommand.self,
            DoctorCommand.self,
            ConfigCommand.self,
        ]
    )
}
