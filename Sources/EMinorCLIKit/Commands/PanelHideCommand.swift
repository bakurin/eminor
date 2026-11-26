import ArgumentParser
import EMinorCore

struct PanelHideCommand: AppCommand {
    static let configuration = CommandConfiguration(
        commandName: "hide",
        abstract: "Hide the panel."
    )

    @OptionGroup var control: ControlOptions

    func controlCommand() -> ControlCommand {
        .panelHide
    }
}
