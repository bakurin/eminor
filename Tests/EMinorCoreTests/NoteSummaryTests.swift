import Foundation
import Testing

@testable import EMinorCore

struct NoteSummaryTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2024-03-01T08:00:00Z
    private static let birth = Date(timeIntervalSince1970: 1_709_280_000)
    // 2025-06-15T12:00:00Z
    private static let modified = Date(timeIntervalSince1970: 1_749_988_800)
    private static let attributes = FileAttributes(modified: modified, birth: birth, identity: nil)

    @Test func readsMetadataTitleAndEffectiveDatesFromTheBytes() throws {
        let text = """
            ---
            id: \(Self.idText)
            created: 2023-01-02T03:04:05Z
            updated: 2026-11-22T14:20:45Z
            tags: [work, acme]
            ---

            # Meeting notes

            body

            """

        let summary = NoteSummary(
            path: try NotePath("work/acme.md"),
            data: Data(text.utf8),
            attributes: Self.attributes
        )

        #expect(summary.path == (try NotePath("work/acme.md")))
        #expect(summary.id == NoteID(Self.idText))
        #expect(summary.frontmatterID == NoteID(Self.idText))
        #expect(!summary.isDuplicateID)
        #expect(summary.title == "Meeting notes")
        #expect(summary.tags == (try tags("work", "acme")))
        #expect(summary.created == Date(timeIntervalSince1970: 1_672_628_645))
        #expect(summary.updated == Date(timeIntervalSince1970: 1_795_357_245))
        #expect(!summary.isFrontmatterInvalid)
        #expect(summary.isReadable)
        #expect(summary.attributes == Self.attributes)
    }

    @Test func missingFrontmatterDatesUseTheFileAttributes() throws {
        let summary = NoteSummary(
            path: try NotePath("acme.md"),
            data: Data("plain\n".utf8),
            attributes: Self.attributes
        )

        #expect(summary.id == nil)
        #expect(summary.created == Self.birth)
        #expect(summary.updated == Self.modified)
        #expect(summary.title == "plain")
    }

    @Test(arguments: ["", "---\nid: \(idText)\n---\n", "\n  \n\t\n", "#\n## \n", "---\nid: nope\n---\n"])
    func titleFallsBackToTheFilenameWithoutExtension(text: String) throws {
        let summary = NoteSummary(
            path: try NotePath("work/Acme Corp.MD"),
            data: Data(text.utf8),
            attributes: Self.attributes
        )

        expectSameBytes(summary.title, "Acme Corp")
    }

    @Test func titleFallbackKeepsTheFilenameBytes() throws {
        let summary = NoteSummary(path: try NotePath("cafe\u{301}.md"), data: Data(), attributes: Self.attributes)

        expectSameBytes(summary.title, "cafe\u{301}")
    }

    @Test func readsAFileWithAByteOrderMark() throws {
        let text = "\u{FEFF}---\nid: \(Self.idText)\ntags: [a]\n---\n\nTitle\n"

        let summary = NoteSummary(path: try NotePath("acme.md"), data: Data(text.utf8), attributes: Self.attributes)

        #expect(summary.id == NoteID(Self.idText))
        #expect(summary.tags == (try tags("a")))
        #expect(summary.title == "Title")
        #expect(!summary.isFrontmatterInvalid)
    }

    @Test func invalidFrontmatterHasNoMetadata() throws {
        let text = "---\nid: nope\ntags: [a]\ncreated: 2023-01-02T03:04:05Z\n---\n\nbody\n"

        let summary = NoteSummary(path: try NotePath("acme.md"), data: Data(text.utf8), attributes: Self.attributes)

        #expect(summary.id == nil)
        #expect(summary.frontmatterID == nil)
        #expect(!summary.isDuplicateID)
        #expect(summary.tags.isEmpty)
        #expect(summary.isFrontmatterInvalid)
        #expect(summary.isReadable)
        #expect(summary.title == "body")
        #expect(summary.created == Self.birth)
        #expect(summary.updated == Self.modified)
    }

    @Test func invalidUTF8IsListedUnderItsFilename() throws {
        let data = Data("---\nid: \(Self.idText)\n---\n\nTitle ".utf8) + Data([0xFF, 0xFE, 0x0A])

        let summary = NoteSummary(path: try NotePath("work/Acme.md"), data: data, attributes: Self.attributes)

        #expect(!summary.isReadable)
        #expect(summary.title == "Acme")
        #expect(summary.id == nil)
        #expect(summary.frontmatterID == nil)
        #expect(summary.tags.isEmpty)
        #expect(!summary.isFrontmatterInvalid)
        #expect(summary.created == Self.birth)
        #expect(summary.updated == Self.modified)
    }

    // MARK: Ownership

    @Test func aNonOwnerHidesItsIDAndIsMarkedDuplicate() throws {
        let text = "---\nid: \(Self.idText)\n---\n\nbody\n"
        let summary = NoteSummary(path: try NotePath("copy.md"), data: Data(text.utf8), attributes: Self.attributes)

        let copy = summary.assigningOwnership(false)

        #expect(copy.id == nil)
        #expect(copy.isDuplicateID)
        #expect(copy.frontmatterID == NoteID(Self.idText))
        #expect(copy.assigningOwnership(true) == summary)
    }

    @Test func aNoteWithoutIDIsNeverADuplicate() throws {
        let summary = NoteSummary(
            path: try NotePath("plain.md"),
            data: Data("body\n".utf8),
            attributes: Self.attributes
        )

        let copy = summary.assigningOwnership(false)

        #expect(copy.id == nil)
        #expect(!copy.isDuplicateID)
    }

    private func tags(_ names: String...) throws -> [EMinorCore.Tag] {
        try names.map { try EMinorCore.Tag($0) }
    }
}
