import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigPathCommandTests {
    @Test func pathPrintsTheConfigFileWithoutReadingIt() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig("not json")

            let result = await fixture.run("path")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, fixture.homePath + "/.config/eminor/config.json\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func pathAsJSON() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("path", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object.count == 1)
            #expect(object["path"] as? String == fixture.homePath + "/.config/eminor/config.json")
        }
    }
}
