#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct AppControlHandlerTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        nonisolated private static let acmeID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
        private static let acme = "---\nid: \(acmeID)\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"

        private func makeHandler(
            _ fixture: SessionFixture,
            panel: FakePanel = FakePanel()
        ) -> (AppControlHandler, FakePanel) {
            (AppControlHandler(session: fixture.session, panel: panel, version: "1.2.3"), panel)
        }

        private func failure(
            of command: ControlCommand,
            from handler: AppControlHandler
        ) async -> ControlError? {
            do {
                _ = try await handler.handle(command)
                return nil
            } catch {
                return error
            }
        }

        @Test(arguments: [NoteOpenMode.markdown, .visual])
        func noteOpenPassesTheModeToTheSession(_ mode: NoteOpenMode) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                fixture.session.openNotesIn = mode == .markdown ? .visual : .markdown
                let (handler, _) = makeHandler(fixture)

                _ = try await handler.handle(.noteOpen(ref: "acme", mode: mode))

                #expect(fixture.session.mode == mode)
            }
        }

        @Test func pingAndPanelCommandsAnswerWhileTheFirstScanIsHeld() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let gate = GatedFileAccess()
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                let panel = FakePanel()
                let handler = AppControlHandler(session: session, panel: panel, version: "1.2.3")
                gate.holdNext(.reading)
                let scanning = Task {
                    await session.setNotesFolder(makeStore(root: root, fileAccess: gate), folderKey: "notes")
                }
                await gate.waitUntilHeld()

                let result7261 = try await handler.handle(.ping)

                #expect(result7261 == .ping(app: "1.2.3"))
                let result7568 = try await handler.handle(.panelShow)
                #expect(result7568 == .panel(isVisible: true))
                let result3179 = try await handler.handle(.panelHide)
                #expect(result3179 == .panel(isVisible: false))
                let result1269 = try await handler.handle(.panelToggle)
                #expect(result1269 == .panel(isVisible: true))

                gate.release()
                _ = await scanning.value
            }
        }

        @Test func pingReportsTheVersionAndProtocolOne() async throws {
            try await withTemporaryRoot { root in
                let (handler, _) = makeHandler(await SessionFixture(root: root))

                let result = try await handler.handle(.ping)

                #expect(result == .ping(app: "1.2.3"))
                #expect(result.json == .object(["app": .string("1.2.3"), "protocol": .integer(1)]))
            }
        }

        @Test func panelShowAndHideReachThePanel() async throws {
            try await withTemporaryRoot { root in
                let (handler, panel) = makeHandler(await SessionFixture(root: root))

                let result4658 = try await handler.handle(.panelShow)

                #expect(result4658 == .panel(isVisible: true))
                #expect(panel.shows == 1)
                let result3179 = try await handler.handle(.panelHide)
                #expect(result3179 == .panel(isVisible: false))
                #expect(panel.hides == 1)
            }
        }

        @Test func panelToggleHidesAVisiblePanelAndShowsAHiddenOne() async throws {
            try await withTemporaryRoot { root in
                let (handler, panel) = makeHandler(await SessionFixture(root: root))

                let result9059 = try await handler.handle(.panelToggle)

                #expect(result9059 == .panel(isVisible: true))
                #expect(panel.isVisible)
                let result2940 = try await handler.handle(.panelToggle)
                #expect(result2940 == .panel(isVisible: false))
                #expect(!panel.isVisible)
            }
        }

        @Test(arguments: ["2c1d4a77", "acme", "acme.md", AppControlHandlerTests.acmeID])
        func noteOpenByRefOpensTheNoteAndShowsThePanel(ref: String) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("other.md"))
                let (handler, panel) = makeHandler(fixture)

                let result = try await handler.handle(.noteOpen(ref: ref))

                #expect(result == .noteOpened(id: NoteID(Self.acmeID), path: try NotePath("acme.md")))
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
                #expect(panel.isVisible)
            }
        }

        @Test func aNoteOverOneMebibyteOpensAndTheSessionShowsTheTooLargePlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile(
                    "big.md",
                    "# Big\n" + String(repeating: "x", count: 1_048_576),
                    in: root,
                    modified: Self.past
                )
                let fixture = await SessionFixture(root: root)
                let (handler, panel) = makeHandler(fixture)

                let result = try await handler.handle(.noteOpen(ref: "big"))

                #expect(result == .noteOpened(id: nil, path: try NotePath("big.md")))
                #expect(fixture.session.content == .tooLarge(try NotePath("big.md")))
                #expect(panel.isVisible)
            }
        }

        @Test func aNoteWrittenAfterTheLastScanIsFoundByARescan() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let (handler, _) = makeHandler(fixture)
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)

                let result = try await handler.handle(.noteOpen(ref: "2c1d4a77"))

                #expect(result == .noteOpened(id: NoteID(Self.acmeID), path: try NotePath("acme.md")))
            }
        }

        @Test func anUnknownRefIsNotFoundWithoutShowingThePanel() async throws {
            try await withTemporaryRoot { root in
                let (handler, panel) = makeHandler(await SessionFixture(root: root))

                let error = await failure(of: .noteOpen(ref: "ffff0000"), from: handler)

                #expect(error?.code == .notFound)
                #expect(!panel.isVisible)
            }
        }

        @Test func anAmbiguousSuffixIsReportedWithoutCandidates() async throws {
            try await withTemporaryRoot { root in
                let first = "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\n---\n# One\n"
                let second = "---\nid: 0193a2b4-7c1e-7d3a-9f00-aaaaaaaa4a77\n---\n# Two\n"
                try writeNoteFile("one.md", first, in: root, modified: Self.past)
                try writeNoteFile("two.md", second, in: root, modified: Self.past)
                let (handler, _) = makeHandler(await SessionFixture(root: root))

                let error = await failure(of: .noteOpen(ref: "4a77"), from: handler)

                #expect(error?.code == .ambiguous)
                #expect(error?.message.contains("one.md") == false)
                #expect(error?.message.contains("two.md") == false)
            }
        }

        @Test func anInvalidPathIsAnInvalidArgument() async throws {
            try await withTemporaryRoot { root in
                let (handler, _) = makeHandler(await SessionFixture(root: root))

                let error = await failure(of: .noteOpen(ref: "../outside"), from: handler)

                #expect(error?.code == .invalidArgument)
            }
        }

        @Test func withoutANotesFolderNoteOpenIsNotFound() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "notes")
            let handler = AppControlHandler(session: session, panel: FakePanel(), version: "1")

            let error = await failure(of: .noteOpen(ref: "acme"), from: handler)

            #expect(error == ControlError(code: .notFound, message: "no notes folder is set up"))
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveIsInternalAndShowsThePanel() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                let (handler, panel) = makeHandler(fixture)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
                defer {
                    // Cleanup of the temporary root needs write access again
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
                }

                let error = await failure(of: .noteOpen(ref: "other"), from: handler)

                #expect(error == ControlError(code: .internal, message: "could not save the open note"))
                #expect(panel.isVisible)
                #expect(fixture.session.banner == .leaveRefused)
            }
        }

        @Test func noteOpenAnswersOverTheWire() async throws {
            try await withShortTemporaryDirectory { directory in
                let root = directory.appending(path: "notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let (handler, panel) = makeHandler(fixture)
                let socket = directory.appending(path: "e.sock", directoryHint: .notDirectory)
                let server = ControlServer(socketURL: socket, handler: handler)
                try await server.start()

                let client = ControlClient(socketURL: socket)
                let opened = try await client.send(.noteOpen(ref: "acme"))
                let missing = try await client.send(.noteOpen(ref: "ffff0000"))
                await server.stop()

                #expect(
                    opened
                        == .success(
                            .object(["id": .string(Self.acmeID), "path": .string("acme.md")])
                        )
                )
                guard case .failure(let error) = missing else {
                    Issue.record("expected an error reply")
                    return
                }
                #expect(error.code == .notFound)
                #expect(panel.isVisible)
            }
        }
    }
#endif
