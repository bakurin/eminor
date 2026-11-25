import ArgumentParser
import EMinorCore

// The folder, tag and limit options of the commands that list notes
struct FilterOptions: ParsableArguments {
    @Option(help: ArgumentHelp("Only notes in this folder and its subfolders.", valueName: "folder"))
    var folder = ""

    @Option(
        name: .customLong("tag"),
        help: ArgumentHelp(
            "Only notes with this tag or a tag nested in it; repeat to require several tags.",
            valueName: "tag"
        )
    )
    var tags: [String] = []

    @Option(help: ArgumentHelp("Show at most this many notes.", valueName: "n"))
    var limit: Int?

    func noteFilter() throws(CLIError) -> NoteFilter {
        NoteFilter(folder: FolderArgument.normalized(folder), tags: try TagArgument.parse(tags))
    }

    func validatedLimit() throws(CLIError) -> Int? {
        if let limit, limit < 1 {
            throw CLIError.usage("--limit must be a whole number of at least 1, not \(limit)")
        }
        return limit
    }
}
