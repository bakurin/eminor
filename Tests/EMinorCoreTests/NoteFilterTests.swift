import Foundation
import Testing

@testable import EMinorCore

struct NoteFilterTests {
    private static let attributes = FileAttributes(
        modified: Date(timeIntervalSince1970: 1_749_988_800),
        birth: nil,
        identity: nil
    )

    @Test(arguments: ["a.md", "work/a.md", "work/clients/a.md", "workshop/a.md"])
    func rootFolderMatchesEveryNote(path: String) throws {
        let filter = NoteFilter()

        #expect(filter.matches(try summary(path), folderComponents: []))
    }

    @Test(arguments: [
        ("work/a.md", true),
        ("work/clients/a.md", true),
        ("workshop/a.md", false),
        ("a.md", false),
        ("home/work/a.md", false),
        ("Work/a.md", false),
    ])
    func folderMatchesWholeLeadingComponents(path: String, isMatch: Bool) throws {
        let filter = NoteFilter(folder: "work")

        #expect(filter.matches(try summary(path), folderComponents: ["work"]) == isMatch)
    }

    @Test func nestedFolderRequiresEveryComponent() throws {
        let filter = NoteFilter(folder: "work/clients")
        let components = ["work", "clients"]

        #expect(filter.matches(try summary("work/clients/acme/a.md"), folderComponents: components))
        #expect(!filter.matches(try summary("work/a.md"), folderComponents: components))
        #expect(!filter.matches(try summary("work/other/a.md"), folderComponents: components))
    }

    @Test func folderComponentsCompareBytes() throws {
        let filter = NoteFilter(folder: "caf\u{E9}")

        #expect(filter.matches(try summary("caf\u{E9}/a.md"), folderComponents: ["caf\u{E9}"]))
        #expect(!filter.matches(try summary("cafe\u{301}/a.md"), folderComponents: ["caf\u{E9}"]))
    }

    @Test func everyFilterTagIsRequired() throws {
        let filter = NoteFilter(tags: try tags("work", "urgent"))

        #expect(filter.matches(try summary("a.md", tags: "work", "Urgent", "home"), folderComponents: []))
        #expect(!filter.matches(try summary("a.md", tags: "work"), folderComponents: []))
        #expect(!filter.matches(try summary("a.md"), folderComponents: []))
    }

    @Test func nestedNoteTagsMatchTheirParent() throws {
        let filter = NoteFilter(tags: try tags("work"))

        #expect(filter.matches(try summary("a.md", tags: "work/clients/acme"), folderComponents: []))
        #expect(!filter.matches(try summary("a.md", tags: "workshop"), folderComponents: []))
    }

    @Test func parentNoteTagDoesNotMatchNestedFilterTag() throws {
        let filter = NoteFilter(tags: try tags("work/clients"))

        #expect(!filter.matches(try summary("a.md", tags: "work"), folderComponents: []))
    }

    @Test func folderAndTagsMustBothMatch() throws {
        let filter = NoteFilter(folder: "work", tags: try tags("urgent"))

        #expect(filter.matches(try summary("work/a.md", tags: "urgent"), folderComponents: ["work"]))
        #expect(!filter.matches(try summary("home/a.md", tags: "urgent"), folderComponents: ["work"]))
        #expect(!filter.matches(try summary("work/a.md", tags: "home"), folderComponents: ["work"]))
    }

    private func summary(_ path: String, tags names: String...) throws -> NoteSummary {
        let text = names.isEmpty ? "body\n" : "---\ntags: [\(names.joined(separator: ", "))]\n---\nbody\n"
        return NoteSummary(path: try NotePath(path), data: Data(text.utf8), attributes: Self.attributes)
    }
}
