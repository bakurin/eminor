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
        try #require(!matches.isEmpty, "project.yml has no MARKETING_VERSION")
        for match in matches {
            #expect(String(match.1) == EMinorVersion.current)
        }
    }
}
