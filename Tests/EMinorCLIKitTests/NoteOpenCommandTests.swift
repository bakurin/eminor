#if os(macOS) || os(iOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCLIKit

    struct NoteOpenCommandTests {
        private static let noteID = NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77")

        private func withServer(
            respond: @escaping @Sendable (ControlCommand) -> Result<ControlResult, ControlError>,
            _ body: (CLITestHarness, ControlServerFixture) async throws -> Void
        ) async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                let fixture = try ControlServerFixture(
                    harness: harness,
                    handler: RecordingControlHandler(respond: respond)
                )
                try await fixture.start()
                do {
                    try await body(harness, fixture)
                } catch {
                    await fixture.stop()
                    throw error
                }
                await fixture.stop()
            }
        }

        @Test func sendsTheReferenceUnchangedAndPrintsNothing() async throws {
            let path = try NotePath("work/a.md")
            try await withServer(respond: { _ in .success(.noteOpened(id: Self.noteID, path: path)) }) {
                harness,
                fixture in
                let result = await harness.run("note", "open", "A1b2")

                #expect(result.exitCode == 0)
                #expect(result.standardOutput == "")
                #expect(result.standardError == "")
                #expect(fixture.handler.commands == [.noteOpen(ref: "A1b2")])
                #expect(harness.launches.count == 0)
            }
        }

        @Test(arguments: [true, false])
        func jsonPrintsIDAndPath(hasID: Bool) async throws {
            let path = try NotePath("work/a.md")
            let id = hasID ? Self.noteID : nil
            try await withServer(respond: { _ in .success(.noteOpened(id: id, path: path)) }) { harness, _ in
                let result = await harness.run("note", "open", "a1b2", "--json")

                #expect(result.exitCode == 0)
                let object = try #require(result.decodedStandardOutput() as? [String: Any])
                #expect(object["path"] as? String == "work/a.md")
                if hasID {
                    #expect(object["id"] as? String == Self.noteID?.description)
                } else {
                    #expect(object["id"] is NSNull)
                }
                #expect(object.count == 2)
            }
        }

        @Test(arguments: [ControlError.Code.notFound, .ambiguous])
        func notFoundAndAmbiguousExitTwoWithTheAppsMessage(code: ControlError.Code) async throws {
            let message = "the app says no for a1b2"
            try await withServer(respond: { _ in .failure(ControlError(code: code, message: message)) }) {
                harness,
                _ in
                let text = await harness.run("note", "open", "a1b2")
                let json = await harness.run("note", "open", "a1b2", "--json")

                #expect(text.exitCode == 2)
                #expect(text.standardOutput == "")
                #expect(text.standardError == "error: \(message)\n")
                #expect(json.exitCode == 2)
                let jsonCode = try json.errorCode()
                #expect(jsonCode == code.rawValue)
            }
        }

        @Test(arguments: [
            (["--markdown"], NoteOpenMode?.some(.markdown)),
            (["--visual"], .some(.visual)),
            (["--edit"], .some(.markdown)),
            (["--preview"], .some(.visual)),
            ([], nil),
        ])
        func sendsTheModeTheFlagNames(flags: [String], mode: NoteOpenMode?) async throws {
            let path = try NotePath("a.md")
            try await withServer(respond: { _ in .success(.noteOpened(id: nil, path: path)) }) { harness, fixture in
                let result = await harness.run(arguments: ["note", "open", "a1b2"] + flags)

                #expect(result.exitCode == 0)
                #expect(fixture.handler.commands == [.noteOpen(ref: "a1b2", mode: mode)])
            }
        }

        @Test(arguments: [
            ["--visual", "--markdown"], ["--preview", "--edit"], ["--visual", "--edit"], ["--markdown", "--preview"],
        ])
        func twoModeFlagsAreAUsageErrorInTextAndJSON(flags: [String]) async throws {
            try await withServer(respond: { _ in .failure(ControlError(code: .internal, message: "unexpected")) }) {
                harness,
                fixture in
                let text = await harness.run(arguments: ["note", "open", "a1b2"] + flags)
                let json = await harness.run(arguments: ["note", "open", "a1b2"] + flags + ["--json"])

                #expect(text.exitCode == 1)
                #expect(text.standardOutput == "")
                #expect(text.standardError.contains("--visual and --markdown"))
                #expect(json.exitCode == 1)
                let jsonCode = try json.errorCode()
                #expect(jsonCode == "invalid_argument")
                #expect(fixture.handler.commands.isEmpty)
            }
        }

        @Test func helpListsTheModeFlags() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run("note", "open", "--help")

                #expect(result.standardOutput.contains("--visual"))
                #expect(result.standardOutput.contains("--markdown"))
                #expect(!result.standardOutput.contains("--edit"))
                #expect(!result.standardOutput.contains("--preview"))
            }
        }

        @Test func dirIsAUsageError() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run("note", "open", "a1b2", "--dir", "somewhere")

                #expect(result.exitCode == 1)
                #expect(result.standardError.contains("--dir"))
            }
        }

        @Test func missingReferenceIsAUsageError() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run("note", "open")

                #expect(result.exitCode == 1)
                #expect(result.standardOutput == "")
                #expect(result.standardError.contains("ref"))
            }
        }
    }
#endif
