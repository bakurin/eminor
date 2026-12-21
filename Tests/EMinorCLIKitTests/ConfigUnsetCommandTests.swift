import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ConfigUnsetCommandTests {
    @Test func unsetOfAMissingKeyCreatesNothing() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)

            let result = await fixture.run("unset", "fontSize", "--json")

            #expect(result.exitCode == 0)
            #expect(!fixture.configExists())
            let dotConfig = fixture.harness.homeDirectory.appending(path: ".config")
            #expect(!FileManager.default.fileExists(atPath: dotConfig.path(percentEncoded: false)))
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? Int == 14)
            #expect(object["source"] as? String == "default")
        }
    }

    @Test func unsetOfAMissingKeyLeavesAHandFormattedFileAsItIs() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            let original = "{ \"fontSize\":12 }"
            try fixture.writeConfig(original)

            let result = await fixture.run("unset", "hotkey")

            #expect(result.exitCode == 0)
            #expect(try fixture.configBytes() == Data(original.utf8))
        }
    }

    @Test func unsetRemovesTheKeyAndPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": 12, "custom": true}"#)

            let result = await fixture.run("unset", "fontSize")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            let values = try fixture.storedValues()
            #expect(values["fontSize"] == nil)
            #expect(values["custom"] == .bool(true))
        }
    }

    @Test func unsetOpenNotesInReportsPreview() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"openNotesIn": "edit"}"#)

            let result = await fixture.run("unset", "openNotesIn", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? String == "visual")
            #expect(object["source"] as? String == "default")
            #expect(try fixture.storedValues()["openNotesIn"] == nil)
        }
    }

    @Test func unsetFormatBarReportsTheDefault() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"formatBar": true}"#)

            let result = await fixture.run("unset", "formatBar", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["value"] as? Bool == false)
            #expect(object["source"] as? String == "default")
            #expect(try fixture.storedValues()["formatBar"] == nil)
        }
    }

    @Test func unsetReportsTheDefaultIgnoringOverrides() async throws {
        try await withTemporaryRoot { root in
            var fixture = try ConfigFixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]
            try fixture.writeConfig(#"{"notesDir": "~/Notes"}"#)

            let result = await fixture.run("unset", "notesDir", "--dir", "/from/flag", "--json")

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["key"] as? String == "notesDir")
            #expect(object["value"] is NSNull)
            #expect(object["source"] as? String == "default")
        }
    }

    @Test func unsetWarnsAboutAnotherKeysInvalidValue() async throws {
        try await withTemporaryRoot { root in
            let fixture = try ConfigFixture(root: root)
            try fixture.writeConfig(#"{"fontSize": "big", "appearance": "dark"}"#)

            let result = await fixture.run("unset", "appearance")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, ConfigFixture.invalidFontSizeWarning)
            #expect(try fixture.storedValues()["fontSize"] == .string("big"))
        }
    }
}
