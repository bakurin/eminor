import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FileIdentityTests {
    @Test func aRenameKeepsTheIdentityAndACopyHasAnother() async throws {
        try await withTemporaryRoot { root in
            let original = root.appending(component: "acme.md")
            let renamed = root.appending(component: "acme corp.md")
            let copy = root.appending(component: "acme corp copy.md")
            try Data("text".utf8).write(to: original)
            let identity = try #require(try identity(of: original))

            try FileManager.default.moveItem(at: original, to: renamed)
            try FileManager.default.copyItem(at: renamed, to: copy)

            #expect(try self.identity(of: renamed) == identity)
            #expect(try self.identity(of: copy) != identity)
        }
    }

    @Test func attributesWithoutAFileNumberHaveNoIdentity() {
        #expect(FileIdentity(attributes: [.systemNumber: NSNumber(value: 1)]) == nil)
        #expect(FileIdentity(attributes: [.systemFileNumber: NSNumber(value: 1)]) == nil)
    }

    private func identity(of url: URL) throws -> FileIdentity? {
        FileIdentity(attributes: try FileManager.default.attributesOfItem(atPath: url.path))
    }
}
