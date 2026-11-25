import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigChangeTests {
    @Test(arguments: [
        ("{", "the config file is not valid JSON"),
        ("[1]", "the config file does not hold a JSON object"),
        (#"{"version": 2, "fontSize": 12}"#, "the config file was written by a newer version of E Minor"),
    ])
    func setAndUnsetRefuseAnInvalidOrNewerFile(contents: String, message: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(contents)

            let set = await fixture.run("set", "fontSize", "16")
            let unset = await fixture.run("unset", "fontSize", "--json")

            #expect(set.exitCode == 1)
            #expect(set.standardError.hasPrefix("error: \(message)"))
            #expect(unset.exitCode == 1)
            let object = try #require(try unset.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "config_invalid")
            #expect(try fixture.configBytes() == Data(contents.utf8))
        }
    }
}
