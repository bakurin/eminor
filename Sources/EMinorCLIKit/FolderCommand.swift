import ArgumentParser

struct FolderCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "folder",
        abstract: "Show the folders in the notes root.",
        subcommands: [FolderListCommand.self]
    )
}
