import ArgumentParser
import EMinorCore

struct NoteListCommand: NotesCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List notes, most recently updated first."
    )

    @OptionGroup var filter: FilterOptions

    @Flag(name: .long, help: "List only pinned notes.")
    var pinned = false

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let noteFilter = try filter.noteFilter()
        let limit = try filter.validatedLimit()
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let matches: [NoteSummary]
        do throws(StoreError) {
            matches = try await store.summaries(matching: noteFilter)
        } catch {
            throw CLIError(error)
        }
        let candidates = pinned ? matches.filter(\.isPinned) : matches
        let summaries = limit.map { Array(candidates.prefix($0)) } ?? candidates
        if output.isJSON {
            output.writeJSON(.array(summaries.map { NoteJSON(summary: $0).jsonValue }))
        } else {
            for summary in summaries {
                output.writeListLine(summary)
            }
        }
        return .success
    }
}
