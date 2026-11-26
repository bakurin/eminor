import ArgumentParser

struct PanelCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "panel",
        abstract: "Show or hide the E Minor panel.",
        subcommands: [PanelShowCommand.self, PanelHideCommand.self, PanelToggleCommand.self]
    )
}
