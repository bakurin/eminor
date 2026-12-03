import Foundation
import Testing

@testable import EMinorCLIKit

struct EMinorVersionTests {
    @Test func everyMarketingVersionMatchesTheCLIVersion() throws {
        let projectURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("project.yml")
        let project = try String(contentsOf: projectURL, encoding: .utf8)

        let matches = project.matches(of: /MARKETING_VERSION:\s*"?([^"\s]+)"?/)
        try #require(matches.count == 1, "project.yml must have exactly one MARKETING_VERSION")
        let match = try #require(matches.first)
        #expect(String(match.1) == EMinorVersion.current)
    }

    @Test func theCLIVersionHasTheReleaseTagForm() {
        #expect(EMinorVersion.current.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil)
    }
}
