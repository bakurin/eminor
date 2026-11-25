import ArgumentParser

// The options every leaf command accepts after its name
struct GlobalOptions: ParsableArguments {
    @Option(
        name: .customLong("dir"),
        help: ArgumentHelp("The notes folder; overrides EMINOR_DIR and the config file.", valueName: "path")
    )
    var directory: String?

    @Flag(name: .customLong("json"), help: "Print results and errors as JSON.")
    var isJSON = false
}
