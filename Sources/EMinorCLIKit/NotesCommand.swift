// A command that works on the notes folder and so accepts the global options, including `--dir`
protocol NotesCommand: EMinorCommand {
    var global: GlobalOptions { get }
}

extension NotesCommand {
    var isJSONOutput: Bool {
        global.isJSON
    }
}
