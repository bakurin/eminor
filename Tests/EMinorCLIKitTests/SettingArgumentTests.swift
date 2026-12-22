import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct SettingArgumentTests {
    @Test(arguments: [
        ["get", "font"], ["set", "version", "1"], ["unset", "NotesDir"], ["get", "editorFont"],
        ["set", "editorFont", "x"], ["unset", "editorFont"],
    ])
    func unknownKeyIsInvalidAndListsTheKeys(arguments: [String]) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let text = await fixture.harness.run(arguments: ["config"] + arguments)
            let json = await fixture.harness.run(arguments: ["config"] + arguments + ["--json"])

            let message =
                "'\(arguments[1])' is not a setting; use one of notesDir, hotkey, appearance, fontSize, "
                + "hideOnDeactivate, textFont, codeFont, alwaysOnTop, inactiveOpacity, hideScrollBars, openNotesIn, formatBar"
            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "error: \(message)\n")
            #expect(json.exitCode == 1)
            let object = try #require(try json.decodedStandardOutput() as? [String: [String: Any]])
            #expect(object["error"]?["code"] as? String == "invalid_argument")
            #expect(object["error"]?["message"] as? String == message)
            #expect(!fixture.configExists())
        }
    }
}
