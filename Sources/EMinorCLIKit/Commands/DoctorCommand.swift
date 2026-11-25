import ArgumentParser
import EMinorCore

struct DoctorCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Check the notes folder for problems.",
        discussion: """
            Lists notes that cannot be read, empty notes, invalid frontmatter, conflict notes, duplicate IDs, \
            notes without an ID and leftover temporary files. Nothing is changed without --fix, and --fix \
            changes nothing but IDs.
            """
    )

    @Flag(help: "Give a new ID to every note without one and to every note whose ID another note keeps.")
    var fix = false

    @OptionGroup var global: GlobalOptions

    private struct Fix {
        let path: NotePath
        let id: NoteID
    }

    private struct Failure {
        let path: NotePath
        let error: CLIError
    }

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let root = try NotesRoot.resolve(global, context: context, output: output)
        let store = try await root.openStore(context: context)
        let report = try await Self.diagnose(store)
        guard fix else {
            Self.write(report, fixes: nil, failures: nil, root: root, to: output)
            return .success
        }
        var fixes: [Fix] = []
        var failures: [Failure] = []
        for path in (report.missingIDs + report.duplicateIDs.flatMap(\.duplicates)).sorted() {
            do throws(StoreError) {
                fixes.append(Fix(path: path, id: try await store.assignID(path)))
            } catch {
                failures.append(Failure(path: path, error: CLIError(error)))
            }
        }
        Self.write(try await Self.diagnose(store), fixes: fixes, failures: failures, root: root, to: output)
        return failures.isEmpty ? .success : .failure
    }

    private static func diagnose(_ store: FolderStore) async throws(CLIError) -> DoctorReport {
        do {
            return try await store.diagnose()
        } catch {
            throw CLIError(thrown: error)
        }
    }

    // `fixes` and `failures` are `nil` without `--fix`
    private static func write(
        _ report: DoctorReport,
        fixes: [Fix]?,
        failures: [Failure]?,
        root: NotesRoot,
        to output: Output
    ) {
        if output.isJSON {
            output.writeJSON(jsonValue(report, fixes: fixes, failures: failures, root: root))
            return
        }
        let sections: [(heading: String, lines: [String])] = [
            ("Fixed", (fixes ?? []).map { "\($0.path): \($0.id)" }),
            ("Could not fix", (failures ?? []).map { "\($0.path): \($0.error.message)" }),
            ("Notes that cannot be read", report.unreadableNotes.map(\.description)),
            ("Empty notes", report.emptyNotes.map(\.description)),
            ("Invalid frontmatter", report.invalidFrontmatter.map(\.description)),
            ("Conflict notes", report.conflictNotes.map(\.description)),
            (
                "Duplicate IDs",
                report.duplicateIDs.map { group in
                    "\(group.id): "
                        + (["\(group.owner) (kept)"] + group.duplicates.map(\.description)).joined(separator: ", ")
                }
            ),
            ("Notes without an ID", report.missingIDs.map(\.description)),
            (
                "Leftover temporary files (may be a write in progress)",
                report.temporaryFiles.map(root.relativePath(of:))
            ),
        ]
        var blocks = sections.filter { !$0.lines.isEmpty }.map { section in
            ([section.heading + ":"] + section.lines.map { "  " + $0 }).joined(separator: "\n")
        }
        if report.isClean {
            blocks.append("No problems found.")
        }
        output.writeLine(blocks.joined(separator: "\n\n"))
    }

    private static func jsonValue(
        _ report: DoctorReport,
        fixes: [Fix]?,
        failures: [Failure]?,
        root: NotesRoot
    ) -> JSONValue {
        func paths(_ list: [NotePath]) -> JSONValue {
            .array(list.map { .string($0.description) })
        }
        var object: [String: JSONValue] = [
            "unreadableNotes": paths(report.unreadableNotes),
            "emptyNotes": paths(report.emptyNotes),
            "invalidFrontmatter": paths(report.invalidFrontmatter),
            "conflictNotes": paths(report.conflictNotes),
            "duplicateIDs": .array(
                report.duplicateIDs.map { group in
                    .object([
                        "id": .string(group.id.description),
                        "owner": .string(group.owner.description),
                        "duplicates": paths(group.duplicates),
                    ])
                }
            ),
            "missingIDs": paths(report.missingIDs),
            "temporaryFiles": .array(report.temporaryFiles.map { .string(root.relativePath(of: $0)) }),
        ]
        if let fixes {
            object["fixed"] = .array(
                fixes.map { .object(["path": .string($0.path.description), "id": .string($0.id.description)]) }
            )
        }
        if let failures {
            object["failed"] = .array(
                failures.map { failure in
                    .object([
                        "path": .string(failure.path.description),
                        "error": .object(Output.errorObject(failure.error)),
                    ])
                }
            )
        }
        return .object(object)
    }
}
