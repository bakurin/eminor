import ArgumentParser

// The options of the commands that talk to the running app
struct ControlOptions: ParsableArguments {
    @Option(
        name: .customLong("socket"),
        help: ArgumentHelp("The app's control socket; overrides EMINOR_SOCKET.", valueName: "path")
    )
    var socket: String?

    @Flag(name: .customLong("json"), help: "Print results and errors as JSON.")
    var isJSON = false
}
