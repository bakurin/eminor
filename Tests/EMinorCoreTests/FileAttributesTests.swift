import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FileAttributesTests {
    // 2024-03-01T08:00:00Z
    private static let early = Date(timeIntervalSince1970: 1_709_280_000)
    // 2025-06-15T12:00:00.250Z
    private static let middle = Date(timeIntervalSince1970: 1_749_988_800.25)
    // 2026-11-22T14:20:45Z
    private static let late = Date(timeIntervalSince1970: 1_795_357_245)

    struct UpdatedCase: Sendable, CustomTestStringConvertible {
        let frontmatter: Date?
        let modified: Date
        let expected: Date
        let testDescription: String
    }

    static let updatedCases: [UpdatedCase] = [
        UpdatedCase(frontmatter: late, modified: middle, expected: late, testDescription: "frontmatter later"),
        UpdatedCase(frontmatter: early, modified: middle, expected: middle, testDescription: "frontmatter earlier"),
        UpdatedCase(frontmatter: nil, modified: middle, expected: middle, testDescription: "frontmatter missing"),
    ]

    @Test(arguments: updatedCases)
    func effectiveUpdatedIsTheLaterOfFrontmatterAndModificationTime(_ testCase: UpdatedCase) {
        let attributes = FileAttributes(modified: testCase.modified, birth: Self.early, identity: nil)

        #expect(attributes.effectiveUpdated(frontmatter: testCase.frontmatter) == testCase.expected)
    }

    struct CreatedCase: Sendable, CustomTestStringConvertible {
        let frontmatter: Date?
        let birth: Date?
        let modified: Date
        let expected: Date
        let testDescription: String
    }

    static let createdCases: [CreatedCase] = [
        CreatedCase(
            frontmatter: late,
            birth: early,
            modified: middle,
            expected: late,
            testDescription: "frontmatter present"
        ),
        CreatedCase(
            frontmatter: nil,
            birth: early,
            modified: middle,
            expected: early,
            testDescription: "missing, with birth time"
        ),
        CreatedCase(
            frontmatter: nil,
            birth: middle,
            modified: middle,
            expected: middle,
            testDescription: "missing, birth time equal to modification time"
        ),
        CreatedCase(
            frontmatter: nil,
            birth: late,
            modified: middle,
            expected: middle,
            testDescription: "missing, birth time later than modification time"
        ),
        CreatedCase(
            frontmatter: nil,
            birth: nil,
            modified: middle,
            expected: middle,
            testDescription: "missing, without birth time"
        ),
    ]

    @Test(arguments: createdCases)
    func effectiveCreatedFallsBackToBirthTimeThenModificationTime(_ testCase: CreatedCase) {
        let attributes = FileAttributes(modified: testCase.modified, birth: testCase.birth, identity: nil)

        #expect(attributes.effectiveCreated(frontmatter: testCase.frontmatter) == testCase.expected)
    }

    // MARK: Reading from disk

    @Test func readsTheModificationTimeOfARealFile() async throws {
        try await withTemporaryRoot { root in
            let file = root.appending(component: "acme.md")
            try Data("text".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Self.early], ofItemAtPath: file.path)

            let attributes = try #require(try FileAttributes.read(at: file))

            #expect(attributes.modified == Self.early)
        }
    }

    #if canImport(Darwin)
        // Darwin moves the birth time back when an earlier modification time is set, so the later birth time a copy
        // has is set afterwards
        @Test func aBirthTimeAfterTheModificationTimeIsIgnored() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(component: "acme.md")
                try Data("text".utf8).write(to: file)
                try FileManager.default.setAttributes([.modificationDate: Self.early], ofItemAtPath: file.path)
                try FileManager.default.setAttributes([.creationDate: Self.late], ofItemAtPath: file.path)

                let attributes = try #require(try FileAttributes.read(at: file))

                #expect(attributes.birth == Self.late)
                #expect(attributes.effectiveCreated(frontmatter: nil) == Self.early)
                #expect(attributes.effectiveUpdated(frontmatter: nil) == Self.early)
            }
        }

        @Test func readsTheBirthTimeWhereThePlatformRecordsIt() async throws {
            try await withTemporaryRoot { root in
                let file = root.appending(component: "acme.md")
                try Data("text".utf8).write(to: file)
                try FileManager.default.setAttributes(
                    [.creationDate: Self.early, .modificationDate: Self.late],
                    ofItemAtPath: file.path
                )

                let attributes = try #require(try FileAttributes.read(at: file))

                #expect(attributes.birth == Self.early)
                #expect(attributes.modified == Self.late)
                #expect(attributes.effectiveCreated(frontmatter: nil) == Self.early)
            }
        }
    #endif

    @Test func aMissingFileHasNoAttributes() async throws {
        try await withTemporaryRoot { root in
            let attributes = try FileAttributes.read(at: root.appending(component: "missing.md"))

            #expect(attributes == nil)
        }
    }

    @Test func readingAttributesLeavesTheFileUnchanged() async throws {
        try await withTemporaryRoot { root in
            let file = root.appending(component: "acme.md")
            let bytes = Data("---\nid: x\n---\nbody\n".utf8)
            try bytes.write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Self.late], ofItemAtPath: file.path)

            _ = try FileAttributes.read(at: file)

            #expect(try Data(contentsOf: file) == bytes)
            #expect(try FileAttributes.read(at: file)?.modified == Self.late)
        }
    }
}
