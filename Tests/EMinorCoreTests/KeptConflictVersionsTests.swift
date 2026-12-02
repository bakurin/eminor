import Foundation
import Testing

@testable import EMinorCore

struct KeptConflictVersionsTests {
    @Test func remembersVersionsByContentsAndPath() throws {
        let path = try NotePath("a.md")
        var kept = KeptConflictVersions()
        kept.insert(Data("one".utf8), at: path)
        #expect(kept.contains(Data("one".utf8), at: path))
        #expect(!kept.contains(Data("two".utf8), at: path))
        #expect(!kept.contains(Data("one".utf8), at: try NotePath("b.md")))
    }

    @Test func forgetsEverythingInsteadOfGrowingPastTheBound() throws {
        let path = try NotePath("a.md")
        var kept = KeptConflictVersions()
        let large = Data(count: KeptConflictVersions.maximumByteCount)
        kept.insert(Data("small".utf8), at: path)
        kept.insert(large, at: path)
        #expect(!kept.contains(Data("small".utf8), at: path))
        #expect(kept.contains(large, at: path))
    }
}
