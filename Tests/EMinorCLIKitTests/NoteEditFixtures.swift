import EMinorTestSupport
import Foundation
import Testing

// The note that the append, write and tag command tests edit
enum NoteEditFixtures {
    static let inboxID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    static let nowText = "2100-01-01T00:00:00Z"
    static let brokenText = "---\ntags: [unclosed\n---\n# Broken\n"

    static func inboxText(updated: String = "2026-11-22T14:20:45Z", tags: String? = nil, body: String) -> String {
        let tagLine = tags.map { "tags: [\($0)]\n" } ?? ""
        return "---\nid: \(inboxID)\ncreated: 2026-11-22T14:03:11Z\nupdated: \(updated)\n\(tagLine)x: keep me\n---\n\n"
            + body
    }

    static func pinnedInboxText(updated: String = "2026-11-22T14:20:45Z") -> String {
        "---\nid: \(inboxID)\ncreated: 2026-11-22T14:03:11Z\nupdated: \(updated)\npinned: true\nx: keep me\n---\n\n"
            + "# Inbox\n\n- one"
    }

    @discardableResult
    static func writeInbox(tags: String? = nil, body: String = "# Inbox\n\n- one", in root: URL) throws -> URL {
        try writeNoteFile(
            "inbox.md",
            inboxText(tags: tags, body: body),
            in: root,
            modified: StoreFixtures.modified
        )
    }

    static func run(_ arguments: [String], input: String? = nil, root: URL) async -> CLIRunResult {
        var harness = CLITestHarness(root: root)
        if let input {
            harness.standardInput = Data(input.utf8)
        }
        return await harness.run(arguments: ["note"] + arguments)
    }

    static func directory(_ root: URL) -> [String] {
        ["--dir", root.path(percentEncoded: false)]
    }

    // The file is left exactly as the fixture wrote it: same bytes, same modification time
    static func expectUnchanged(_ relativePath: String, text: String, in root: URL) throws {
        expectSameBytes(try readNoteFile(relativePath, in: root), text)
        #expect(try modificationDate(relativePath, in: root) == StoreFixtures.modified)
    }

    private static func modificationDate(_ relativePath: String, in root: URL) throws -> Date? {
        let file = root.appending(path: relativePath, directoryHint: .notDirectory)
        return try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.modificationDate]
            as? Date
    }
}
