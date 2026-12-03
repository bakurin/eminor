import ArgumentParser
import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct CLITests {
    @Test func versionPrintsTheVersion() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("--version")
        }

        #expect(result.exitCode == 0)
        expectSameBytes(result.standardOutput, "\(EMinorVersion.current)\n")
        expectSameBytes(result.standardError, "")
    }

    @Test(arguments: [[], ["--help"], ["-h"]])
    func rootHelpGoesToStandardOutput(arguments: [String]) async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run(arguments: arguments)
        }

        #expect(result.exitCode == 0)
        expectSameBytes(result.standardOutput, RootCommand.helpMessage(columns: 80) + "\n")
        // The expected text comes from the generator the CLI itself calls, so only these checks pin what the help says
        #expect(result.standardOutput.contains("USAGE: eminor <subcommand>"))
        for name in ["note", "search", "folder", "doctor", "config"] {
            #expect(result.standardOutput.contains("  \(name) "))
        }
        expectSameBytes(result.standardError, "")
    }

    @Test(arguments: [
        (["note"], "note"),
        (["config"], "config"),
        (["help", "note"], "note"),
        (["note", "--help"], "note"),
        (["help", "config"], "config"),
    ])
    func groupHelpGoesToStandardOutput(arguments: [String], group: String) async throws {
        let command: any ParsableCommand.Type = group == "note" ? NoteCommand.self : ConfigCommand.self

        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run(arguments: arguments)
        }

        #expect(result.exitCode == 0)
        expectSameBytes(result.standardOutput, RootCommand.helpMessage(for: command, columns: 80) + "\n")
        #expect(result.standardOutput.contains("USAGE: eminor \(group)"))
        expectSameBytes(result.standardError, "")
    }

    @Test(arguments: [["help", "note", "list"], ["note", "list", "--help"]])
    func commandHelpGoesToStandardOutput(arguments: [String]) async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run(arguments: arguments)
        }

        #expect(result.exitCode == 0)
        expectSameBytes(result.standardOutput, RootCommand.helpMessage(for: NoteListCommand.self, columns: 80) + "\n")
        #expect(result.standardOutput.contains("USAGE: eminor note list"))
        expectSameBytes(result.standardError, "")
    }

    @Test(arguments: ["zsh", "bash", "fish"])
    func completionScriptGoesToStandardOutput(shell: String) async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("--generate-completion-script", shell)
        }

        #expect(result.exitCode == 0)
        #expect(result.standardOutput.contains("eminor"))
        #expect(result.standardOutput.hasSuffix("\n"))
        expectSameBytes(result.standardError, "")
    }

    @Test func optionsBeforeTheSubcommandAreAUsageError() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("--dir", root.path(percentEncoded: false), "note", "list")
        }

        #expect(result.exitCode == 1)
        expectSameBytes(result.standardOutput, "")
        #expect(result.standardError.hasPrefix("error: "))
        #expect(result.standardError.contains("'--dir'"))
    }

    @Test func unknownSubcommandIsAUsageError() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("bogus")
        }

        #expect(result.exitCode == 1)
        expectSameBytes(result.standardOutput, "")
        #expect(result.standardError.hasPrefix("error: "))
        #expect(result.standardError.contains("'bogus'"))
        #expect(result.standardError.contains("Usage: eminor <subcommand>"))
        #expect(result.standardError.hasSuffix("\n"))
    }

    @Test func unknownOptionIsAUsageError() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("note", "--bogus")
        }

        #expect(result.exitCode == 1)
        expectSameBytes(result.standardOutput, "")
        #expect(result.standardError.hasPrefix("error: "))
        #expect(result.standardError.contains("'--bogus'"))
    }

    @Test func aValueTheParserRejectsIsAUsageErrorFollowedByTheUsage() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("note", "list", "--limit", "abc")
        }

        #expect(result.exitCode == 1)
        expectSameBytes(result.standardOutput, "")
        #expect(result.standardError.hasPrefix("error: "))
        #expect(result.standardError.contains("'abc'"))
        #expect(result.standardError.contains("Usage: eminor note list"))
        #expect(!result.standardError.contains("Error:"))
        #expect(result.standardError.hasSuffix("\n"))
    }
}

extension CLITests {
    @Test(arguments: [
        (["note", "--bogus", "--json"], "'--bogus'"),
        (["bogus", "--json"], "'--json'"),
        (["note", "cat", "--json"], "'<ref>'"),
    ])
    func usageErrorWithJSONIsTheJSONErrorOnStandardOutput(arguments: [String], culprit: String) async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run(arguments: arguments)
        }

        #expect(result.exitCode == 1)
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(result.standardOutput.utf8))
        guard case .object(let object) = value, case .object(let error)? = object["error"] else {
            Issue.record("not an error object: \(result.standardOutput)")
            return
        }
        #expect(object.count == 1)
        #expect(error["code"] == .string("invalid_argument"))
        guard case .string(let message)? = error["message"] else {
            Issue.record("no message: \(result.standardOutput)")
            return
        }
        #expect(message.contains(culprit))
        #expect(!message.hasPrefix("Error:"))
        #expect(result.standardOutput.hasSuffix("}\n"))
        expectSameBytes(result.standardError, "")
    }

    @Test func jsonAfterTheOptionTerminatorDoesNotSelectJSON() async throws {
        let result = try await withTemporaryRoot { root in
            await CLITestHarness(root: root).run("bogus", "--", "--json")
        }

        #expect(result.exitCode == 1)
        expectSameBytes(result.standardOutput, "")
        #expect(result.standardError.hasPrefix("error: "))
    }
}
