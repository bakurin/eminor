import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigGetCommandTests {
    @Test(arguments: [false, true])
    func getFailsOnAnInvalidFile(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig("{")

            let result = await fixture.harness.run(
                arguments: ["config", "get", "fontSize"] + (isJSON ? ["--json"] : [])
            )

            #expect(result.exitCode == 1)
            if isJSON {
                let object = try #require(try result.decodedStandardOutput() as? [String: [String: Any]])
                #expect(object["error"]?["code"] as? String == "config_invalid")
            } else {
                expectSameBytes(result.standardOutput, "")
                #expect(result.standardError.hasPrefix("error: the config file is not valid JSON"))
            }
        }
    }

    @Test(arguments: [
        ("notesDir", "/Notes"),
        ("hotkey", "shift+cmd+space"),
        ("appearance", "dark"),
        ("fontSize", "20"),
        ("hideOnDeactivate", "true"),
        ("textFont", "monospaced"),
        ("codeFont", "Menlo"),
        ("alwaysOnTop", "false"),
        ("inactiveOpacity", "60"),
        ("hideScrollBars", "false"),
        ("openNotesIn", "markdown"),
        ("formatBar", "true"),
    ])
    func getPrintsEachKeysTextForm(key: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(ConfigFixture.fileValues)

            let result = await fixture.run("get", key)

            #expect(result.exitCode == 0)
            let value = key == "notesDir" ? fixture.homePath + expected : expected
            expectSameBytes(result.standardOutput, value + "\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func getPrintsAFontFamilyName() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"textFont": "JetBrains Mono"}"#)

            let result = await fixture.run("get", "textFont")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "JetBrains Mono\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func getPrintsAnEmptyLineForAnUnsetNotesDir() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("get", "notesDir")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "\n")
        }
    }

    @Test func getPrintsTheDefaultForAnUnsetHideScrollBars() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("get", "hideScrollBars")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "true\n")
        }
    }

    @Test func getPrintsAnEmptyLineForADisabledHotkey() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"hotkey": ""}"#)

            let result = await fixture.run("get", "hotkey")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "\n")
        }
    }

    @Test func getKeepsAnAbsoluteNotesDirAndDropsItsTrailingSlash() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"notesDir": "/Users/someone/Notes/"}"#)

            let result = await fixture.run("get", "notesDir")

            expectSameBytes(result.standardOutput, "/Users/someone/Notes\n")
        }
    }

    @Test func getNotesDirFromTheFlagDoesNotReadTheFile() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig("{")

            let result = await fixture.run("get", "notesDir", "--dir", "/from/flag", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["key"] as? String == "notesDir")
            #expect(object["value"] as? String == "/from/flag")
            #expect(object["source"] as? String == "flag")
        }
    }

    @Test func getNotesDirFromTheEnvironment() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "~/Work"]

            let result = await fixture.run("get", "notesDir", "--json")

            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? String == fixture.homePath + "/Work")
            #expect(object["source"] as? String == "env")
        }
    }

    @Test func getOtherKeysIgnoreTheOverrides() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": ""]
            try fixture.writeConfig(#"{"fontSize": 16}"#)

            let result = await fixture.run("get", "fontSize", "--dir", "", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object.count == 3)
            #expect(object["key"] as? String == "fontSize")
            #expect(object["value"] as? Int == 16)
            #expect(object["source"] as? String == "file")
        }
    }

    @Test func getNotesDirWithAnEmptyFlagIsInvalid() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("get", "notesDir", "--dir", "")

            #expect(result.exitCode == 1)
            #expect(result.standardError.hasPrefix("error: --dir needs a path"))
        }
    }

    @Test func getAsJSONKeepsTheValueTypes() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"hideOnDeactivate": true}"#)

            let hide = await fixture.run("get", "hideOnDeactivate", "--json")
            let notesDir = await fixture.run("get", "notesDir", "--json")

            let hideObject = try #require(try hide.decodedStandardOutput() as? [String: Any])
            #expect(hideObject["value"] as? Bool == true)
            #expect(hideObject["source"] as? String == "file")
            let notesDirObject = try #require(try notesDir.decodedStandardOutput() as? [String: Any])
            #expect(notesDirObject["value"] is NSNull)
            #expect(notesDirObject["source"] as? String == "default")
        }
    }

    @Test func getShowsTheDefaultOfAnInvalidValueWithAWarning() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 14.5}"#)

            let result = await fixture.run("get", "fontSize", "--json")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, ConfigFixture.invalidFontSizeWarning)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? Int == 14)
            #expect(object["source"] as? String == "default")
        }
    }
}
