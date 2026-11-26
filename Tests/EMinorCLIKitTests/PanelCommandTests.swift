#if os(macOS) || os(iOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCLIKit

    struct PanelCommandTests {
        private static let cases: [(name: String, command: ControlCommand, isVisible: Bool)] = [
            ("show", .panelShow, true),
            ("hide", .panelHide, false),
            ("toggle", .panelToggle, true),
        ]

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

        @Test(arguments: cases)
        func sendsTheCommandAndPrintsNothing(name: String, command: ControlCommand, isVisible: Bool) async throws {
            try await withServer(respond: { _ in .success(.panel(isVisible: isVisible)) }) { harness, fixture in
                let result = await harness.run("panel", name)

                #expect(result.exitCode == 0)
                #expect(result.standardOutput == "")
                #expect(result.standardError == "")
                #expect(fixture.handler.commands == [command])
                #expect(harness.launches.count == 0)
            }
        }

        @Test(arguments: cases)
        func jsonPrintsVisibility(name: String, command: ControlCommand, isVisible: Bool) async throws {
            try await withServer(respond: { _ in .success(.panel(isVisible: isVisible)) }) { harness, _ in
                let result = await harness.run("panel", name, "--json")

                #expect(result.exitCode == 0)
                let object = try result.decodedStandardOutput() as? [String: Bool]
                #expect(object == ["visible": isVisible])
            }
        }

        @Test func socketOptionIsHonoured() async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                let fixture = try ControlServerFixture(harness: harness)
                try await fixture.start()
                let result = await harness.run("panel", "show", "--socket", fixture.socketURL.path)
                await fixture.stop()

                #expect(result.exitCode == 0)
                #expect(fixture.handler.commands == [.panelShow])
            }
        }

        @Test func environmentSocketIsHonoured() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                let fixture = try ControlServerFixture(harness: harness)
                harness.environment["EMINOR_SOCKET"] = fixture.socketURL.path
                try await fixture.start()
                let result = await harness.run("panel", "toggle")
                await fixture.stop()

                #expect(result.exitCode == 0)
                #expect(fixture.handler.commands == [.panelToggle])
            }
        }

        @Test func dirIsAUsageError() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run("panel", "show", "--dir", "somewhere")

                #expect(result.exitCode == 1)
                #expect(result.standardError.contains("--dir"))
            }
        }

        @Test(arguments: ["show", "hide", "toggle"])
        func unreachableOverriddenSocketExitsThree(name: String) async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                let socket = root.appending(component: "none.sock").path

                let text = await harness.run("panel", name, "--socket", socket)
                let json = await harness.run("panel", name, "--socket", socket, "--json")

                #expect(text.exitCode == 3)
                #expect(text.standardOutput == "")
                #expect(text.standardError.hasPrefix("error: "))
                #expect(json.exitCode == 3)
                let code = try json.errorCode()
                #expect(code == "app_unreachable")
                #expect(harness.launches.count == 0)
            }
        }

        @Test func handlerInternalErrorExitsOneAsAppError() async throws {
            try await withServer(respond: { _ in .failure(ControlError(code: .internal, message: "boom")) }) {
                harness,
                _ in
                let text = await harness.run("panel", "show")
                let json = await harness.run("panel", "show", "--json")

                #expect(text.exitCode == 1)
                #expect(json.exitCode == 1)
                let code = try json.errorCode()
                #expect(code == "app_error")
            }
        }

        @Test func groupPrintsHelp() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run("panel")

                #expect(result.exitCode == 0)
                #expect(result.standardOutput.contains("SUBCOMMANDS"))
                #expect(result.standardOutput.contains("toggle"))
            }
        }
    }
#endif
