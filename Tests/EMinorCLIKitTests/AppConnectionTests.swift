#if os(macOS) || os(iOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCLIKit

    struct AppConnectionTests {
        private func send(
            _ command: ControlCommand,
            harness: CLITestHarness,
            socket: String? = nil,
            pauseBeforeRetry: (@Sendable () async -> Void)? = nil
        ) async throws -> Result<JSONValue, CLIError> {
            var context = harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
            if let pauseBeforeRetry {
                context.pauseBeforeRetry = pauseBeforeRetry
            }
            let resolved = try ControlSocket.resolve(socket: socket, context: context)
            do {
                return .success(try await AppConnection.send(command, socket: resolved, context: context))
            } catch {
                return .failure(error)
            }
        }

        @Test func runningServerIsNotLaunched() async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                try await ControlServerFixture.with(
                    harness: harness,
                    handler: RecordingControlHandler { _ in .success(.panel(isVisible: true)) }
                ) { fixture in
                    try await fixture.start()

                    let result = try await send(.panelToggle, harness: harness)

                    #expect(try result.get() == .object(["visible": .bool(true)]))
                    #expect(harness.launches.count == 0)
                    #expect(fixture.handler.commands == [.panelToggle])
                }
            }
        }

        @Test func missingServerIsLaunchedOnceThenAnswers() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                try await ControlServerFixture.with(
                    harness: harness,
                    handler: RecordingControlHandler { _ in .success(.panel(isVisible: true)) }
                ) { fixture in
                    harness.launchHook = { try await fixture.start() }

                    let result = try await send(.panelShow, harness: harness)

                    #expect(try result.get() == .object(["visible": .bool(true)]))
                    #expect(harness.launches.count == 1)
                    // One ping to learn the app is up, then the request itself
                    #expect(fixture.handler.commands == [.ping, .panelShow])
                }
            }
        }

        @Test func hideWithoutServerReportsHiddenAndDoesNotLaunch() async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)

                let result = try await send(.panelHide, harness: harness)

                #expect(try result.get() == .object(["visible": .bool(false)]))
                #expect(harness.launches.count == 0)
            }
        }

        @Test func launchThatNeverBringsUpTheServerFailsAfterThirtyPings() async throws {
            try await withShortTemporaryDirectory { root in
                let pauses = LaunchCounter()
                let harness = CLITestHarness(root: root)
                let context = harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
                var counting = context
                counting.pauseBeforeRetry = { pauses.increment() }
                let socket = try ControlSocket.resolve(socket: nil, context: counting)

                let error = await #expect(throws: CLIError.self) {
                    try await AppConnection.send(.panelShow, socket: socket, context: counting)
                }

                #expect(error?.code == .appUnreachable)
                #expect(error?.exitCode == 3)
                #expect(harness.launches.count == 1)
                #expect(pauses.count == 30)
            }
        }

        @Test func failedLaunchFailsAtOnce() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                harness.launchHook = { throw CocoaError(.fileNoSuchFile) }

                let result = try await send(.panelShow, harness: harness)

                guard case .failure(let error) = result else {
                    Issue.record("expected a failure")
                    return
                }
                #expect(error.code == .appUnreachable)
                #expect(error.message.hasPrefix("could not start E Minor"))
                #expect(harness.launches.count == 1)
            }
        }

        @Test(arguments: [ControlCommand.panelShow, .panelHide, .noteOpen(ref: "abcd")])
        func overriddenPathNeverLaunches(command: ControlCommand) async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                let socketPath = root.appending(component: "other.sock").path(percentEncoded: false)

                let result = try await send(command, harness: harness, socket: socketPath)

                guard case .failure(let error) = result else {
                    Issue.record("expected a failure")
                    return
                }
                #expect(error.code == .appUnreachable)
                #expect(error.message.contains(socketPath))
                #expect(harness.launches.count == 0)
            }
        }

        @Test func pingThatTimesOutIsRetriedUntilTheAppAnswers() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                harness.controlTimeouts = ControlTimeouts(reply: .seconds(10), ping: .milliseconds(250))
                let handler = RecordingControlHandler { _ in .success(.panel(isVisible: true)) }
                handler.hold()
                let pauses = LaunchCounter()
                try await ControlServerFixture.with(harness: harness, handler: handler) { fixture in
                    harness.launchHook = { try await fixture.start() }
                    let result = try await send(
                        .panelShow,
                        harness: harness,
                        pauseBeforeRetry: {
                            // The first ping must be inside the handler before it is released, so that it is the
                            // second ping that gets answered
                            if pauses.increment() == 2 {
                                await handler.waitForCommands(count: 1)
                                handler.release()
                            }
                        }
                    )

                    #expect(try result.get() == .object(["visible": .bool(true)]))
                    #expect(handler.commands.last == .panelShow)
                    #expect(handler.commands.filter { $0 == .panelShow }.count == 1)
                }
            }
        }

        @Test func pingsThatKeepTimingOutFailWithoutSendingTheRequest() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                harness.controlTimeouts = ControlTimeouts(reply: .seconds(10), ping: .milliseconds(20))
                let handler = RecordingControlHandler()
                handler.hold()
                try await ControlServerFixture.with(harness: harness, handler: handler) { fixture in
                    harness.launchHook = { try await fixture.start() }
                    let result = try await send(.panelShow, harness: harness)

                    guard case .failure(let error) = result else {
                        Issue.record("expected a failure")
                        return
                    }
                    #expect(error.code == .appUnreachable)
                    #expect(error.message == "E Minor started but did not answer; try again")
                    #expect(!handler.commands.contains(.panelShow))
                }
            }
        }

        @Test func requestThatTimesOutIsNeitherRetriedNorResent() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                harness.controlTimeouts = ControlTimeouts(reply: .milliseconds(100), ping: .seconds(1))
                try await ControlServerFixture.with(harness: harness) { fixture in
                    fixture.handler.hold()
                    try await fixture.start()

                    let result = try await send(.panelToggle, harness: harness)
                    await fixture.handler.waitForCommands(count: 1)
                    // With the handler free again, a last round trip shows that nothing else was queued behind it
                    fixture.handler.release()
                    _ = try await ControlClient(socketURL: fixture.socketURL).send(.ping)

                    guard case .failure(let error) = result else {
                        Issue.record("expected a failure")
                        return
                    }
                    #expect(error.code == .appUnreachable)
                    #expect(error.message.contains("did not answer in time"))
                    #expect(fixture.handler.commands == [.panelToggle, .ping])
                    #expect(harness.launches.count == 0)
                }
            }
        }

        @Test func hideThatTimesOutIsNotReportedAsHidden() async throws {
            try await withShortTemporaryDirectory { root in
                var harness = CLITestHarness(root: root)
                harness.controlTimeouts = ControlTimeouts(reply: .milliseconds(100), ping: .seconds(1))
                try await ControlServerFixture.with(harness: harness) { fixture in
                    fixture.handler.hold()
                    try await fixture.start()

                    let result = try await send(.panelHide, harness: harness)

                    guard case .failure(let error) = result else {
                        Issue.record("expected a failure")
                        return
                    }
                    #expect(error.code == .appUnreachable)
                    #expect(harness.launches.count == 0)
                }
            }
        }

        @Test func failureThatIsNotAnUnreachableSocketDoesNotLaunch() async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                let context = harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
                let socket = try ControlSocket.resolve(socket: nil, context: context)
                try FileManager.default.createDirectory(
                    at: socket.url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data("x".utf8).write(to: socket.url)

                let result = try await send(.panelShow, harness: harness)

                guard case .failure(let error) = result else {
                    Issue.record("expected a failure")
                    return
                }
                #expect(error.code == .appUnreachable)
                #expect(error.message.hasPrefix("could not connect to E Minor"))
                #expect(harness.launches.count == 0)
            }
        }

        @Test func serverErrorIsMappedWithoutRetry() async throws {
            try await withShortTemporaryDirectory { root in
                let harness = CLITestHarness(root: root)
                try await ControlServerFixture.with(
                    harness: harness,
                    handler: RecordingControlHandler { _ in
                        .failure(ControlError(code: .notFound, message: "no such note"))
                    }
                ) { fixture in
                    try await fixture.start()

                    let result = try await send(.noteOpen(ref: "abcd"), harness: harness)

                    guard case .failure(let error) = result else {
                        Issue.record("expected a failure")
                        return
                    }
                    #expect(error.code == .notFound)
                    #expect(error.message == "no such note")
                    #expect(fixture.handler.commands == [.noteOpen(ref: "abcd")])
                }
            }
        }
    }
#endif
