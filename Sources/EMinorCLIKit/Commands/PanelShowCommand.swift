import ArgumentParser
import EMinorCore

struct PanelShowCommand: AppCommand {
    static let configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show the panel and focus it."
    )

    @OptionGroup var control: ControlOptions

    func controlCommand() -> ControlCommand {
        .panelShow
    }
}
