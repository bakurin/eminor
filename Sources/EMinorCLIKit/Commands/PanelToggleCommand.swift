import ArgumentParser
import EMinorCore

struct PanelToggleCommand: AppCommand {
    static let configuration = CommandConfiguration(
        commandName: "toggle",
        abstract: "Show the panel when it is hidden and hide it when it is shown."
    )

    @OptionGroup var control: ControlOptions

    func controlCommand() -> ControlCommand {
        .panelToggle
    }
}
