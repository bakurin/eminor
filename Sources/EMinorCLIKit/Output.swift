import EMinorCore
import Foundation

// The only writer to stdout and stderr for one invocation: results go to stdout, warnings and text-mode errors to
// stderr
struct Output: Sendable {
    let isJSON: Bool
    private let timeZone: TimeZone
    private let writeStandardOutput: @Sendable (String) -> Void
    private let writeStandardError: @Sendable (String) -> Void

    init(context: CLIContext, isJSON: Bool) {
        self.isJSON = isJSON
        timeZone = context.timeZone
        writeStandardOutput = context.writeStandardOutput
        writeStandardError = context.writeStandardError
    }

    func write(_ text: String) {
        writeStandardOutput(text)
    }

    func writeLine(_ line: String) {
        writeStandardOutput(line + "\n")
    }

    func writeJSON(_ value: JSONValue) {
        writeStandardOutput(Self.encoded(value))
    }

    func writeListLine(_ summary: NoteSummary) {
        writeLine(ListLine.format(summary, timeZone: timeZone))
    }

    func warn(_ message: String) {
        writeStandardError("warning: \(message)\n")
    }

    func report(_ error: CLIError) {
        if isJSON {
            writeJSON(.object(["error": .object(Self.errorObject(error))]))
            return
        }
        for note in error.trashed ?? [] {
            writeLine(note.trashPath)
        }
        if let id = error.note?.id {
            writeLine(id.description)
        }
        writeStandardError("error: \(error.message)\n")
        for candidate in error.candidates ?? [] {
            writeStandardError(ListLine.format(candidate, timeZone: timeZone) + "\n")
        }
    }

    static func encoded(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            return String(decoding: try encoder.encode(value), as: UTF8.self) + "\n"
        } catch {
            preconditionFailure("CLI output holds no non-finite numbers, the only values JSON cannot encode: \(error)")
        }
    }

    static func errorObject(_ error: CLIError) -> [String: JSONValue] {
        var object: [String: JSONValue] = [
            "code": .string(error.code.rawValue),
            "message": .string(error.message),
        ]
        if let candidates = error.candidates {
            object["candidates"] = .array(candidates.map { NoteJSON(summary: $0).jsonValue })
        }
        if let trashed = error.trashed {
            object["trashed"] = .array(trashed.map(\.jsonValue))
        }
        if let note = error.note {
            object["note"] = note.jsonValue
        }
        return object
    }
}
