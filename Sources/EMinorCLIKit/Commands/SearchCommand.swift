import ArgumentParser
import EMinorCore
import Foundation

struct SearchCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "search",
        abstract: "Search notes by words and tags.",
        discussion: """
            A note matches when its title or body contains every word, ignoring case and accents. A word such as \
            #work filters by that tag instead. Quote #tag words, which shells read as a comment, and put words \
            that start with '-' after '--' (eminor search -- -draft). Notes whose title contains every word come \
            first, then the most recently updated.
            """
    )

    @Argument(help: ArgumentHelp("The words to search for.", valueName: "word"))
    var words: [String] = []

    @OptionGroup var filter: FilterOptions
    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let text = words.joined(separator: " ")
        guard text.contains(where: { !$0.isWhitespace }) else {
            throw CLIError.usage("give at least one word or #tag to search for")
        }
        let noteFilter = try filter.noteFilter()
        let limit = try filter.validatedLimit()
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let ranked: [SearchMatch]
        do {
            ranked = try await store.search(SearchQuery(text), filter: noteFilter)
        } catch {
            throw CLIError(thrown: error)
        }
        let matches = limit.map { Array(ranked.prefix($0)) } ?? ranked
        if output.isJSON {
            output.writeJSON(.array(matches.map(Self.jsonValue)))
            return .success
        }
        for match in matches {
            output.writeListLine(match.summary)
            if let line = match.line {
                output.writeLine("    " + line.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return .success
    }

    private static func jsonValue(_ match: SearchMatch) -> JSONValue {
        var object = NoteJSON(summary: match.summary).object
        object["line"] = match.line.map { .string($0) } ?? .null
        return .object(object)
    }
}
