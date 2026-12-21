#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionHistoryTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let firstID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
        private static let secondID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a88"
        private static let position = NotePosition(topOffset: 12, selection: 14..<20)

        enum Route: CaseIterable, CustomTestStringConvertible {
            case path
            case ref
            case link
            case existing
            case newNote
            case createNote

            var testDescription: String {
                "\(self)"
            }
        }

        private func frontmatter(_ id: String) -> String {
            "---\nid: \(id)\ncreated: 2026-01-01T00:00:00Z\n---\n"
        }

        private func fixture(in root: URL) async throws -> SessionFixture {
            try writeNoteFile("a.md", frontmatter(Self.firstID) + "# A\nbody\n", in: root, modified: Self.past)
            try writeNoteFile("b.md", frontmatter(Self.secondID) + "# B\nbody\n", in: root, modified: Self.past)
            try writeNoteFile("plain.md", "# Plain\nbody\n", in: root, modified: Self.past)
            let result = await SessionFixture(root: root)
            result.session.currentPosition = { Self.position }
            return result
        }

        private func entries(of session: EditorSession) -> (back: NoteHistory.Entry?, forward: NoteHistory.Entry?) {
            var history = session.history
            return (history.take(.back), history.take(.forward))
        }

        private func leave(_ route: Route, from session: EditorSession) async throws {
            switch route {
            case .path:
                try await session.open(try NotePath("b.md"))
            case .ref:
                _ = try await session.open(ref: "b.md")
            case .link:
                #expect(await session.openLink("b.md") == .opened)
            case .existing:
                try await session.openExisting(try NotePath("b.md"))
            case .newNote:
                try await session.newNote()
            case .createNote:
                try await session.createNote(title: "Created", tags: [])
            }
        }

        @Test(arguments: Route.allCases)
        func leavingANoteByARouteRecordsItWithItsIDModeAndPosition(_ route: Route) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.toggleMode()
                let mode = fixture.session.mode

                try await leave(route, from: fixture.session)

                let recorded = entries(of: fixture.session)
                #expect(
                    recorded.back
                        == .init(key: .id(try #require(NoteID(Self.firstID))), mode: mode, position: Self.position)
                )
                #expect(recorded.forward == nil)
                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: true, canGoForward: false)
                )
            }
        }

        @Test func aFileWithoutAnIDIsRecordedByPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("plain.md"))

                try await fixture.session.open(try NotePath("a.md"))

                #expect(entries(of: fixture.session).back?.key == .path(try NotePath("plain.md")))
            }
        }

        @Test func aCopyCarryingAnotherNotesIDIsRecordedByPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try writeNoteFile("a copy.md", frontmatter(Self.firstID) + "# A\nbody\n", in: root, modified: Self.past)
                try await fixture.store.scan()
                try await fixture.session.open(try NotePath("a copy.md"))

                try await fixture.session.open(try NotePath("b.md"))

                #expect(entries(of: fixture.session).back?.key == .path(try NotePath("a copy.md")))
            }
        }

        @Test func aPlaceholderIsRecordedByPathWithoutPosition() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 500), in: root, modified: Self.past)
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                session.currentPosition = { Self.position }
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")
                try await session.open(try NotePath("big.md"))
                #expect(session.content == .tooLarge(try NotePath("big.md")))

                try await session.open(try NotePath("a.md"))

                #expect(
                    entries(of: session).back
                        == .init(key: .path(try NotePath("big.md")), mode: nil, position: nil)
                )
            }
        }

        @Test func aNewNoteThatGetsItsFileWhileBeingLeftIsRecordedByItsID() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.newNote()
                fixture.session.edit("# Fresh\nbody\n", revision: fixture.session.reloadRevision)

                try await fixture.session.open(try NotePath("a.md"))

                let created = try #require(
                    try FileManager.default.contentsOfDirectory(atPath: root.path).first { $0.hasPrefix("fresh") }
                )
                let summary = try #require(await fixture.store.summary(at: try NotePath(created)))
                #expect(entries(of: fixture.session).back?.key == .id(try #require(summary.id)))
            }
        }

        @Test func reopeningTheShownNoteRecordsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))

                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.toggleMode()

                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: false)
                )
            }
        }

        @Test func anExternalChangeOfTheShownNoteRecordsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try writeNoteFile("a.md", frontmatter(Self.firstID) + "# A\nchanged\n", in: root, modified: Date())

                await fixture.session.checkStep()

                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: false)
                )
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveRecordsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                await #expect(throws: LeaveError.couldNotSave) {
                    try await fixture.session.open(try NotePath("b.md"))
                }

                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: false)
                )
            }
        }

        @Test func anEmptyNewNoteDiscardedOnLeaveRecordsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.createNote(title: "Temp", tags: [])
                fixture.session.edit("", revision: fixture.session.reloadRevision)

                try await fixture.session.open(try NotePath("b.md"))

                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: false)
                )
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aNoteDeletedElsewhereRecordsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appendingPathComponent("a.md"))
                #expect(await fixture.session.saveNow() == false)

                try await fixture.session.open(try NotePath("b.md"))

                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: false)
                )
            }
        }

        @Test func aFolderSwitchRecordsNothing() async throws {
            try await withTemporaryRoot { first in
                try await withTemporaryRoot { second in
                    let fixture = try await fixture(in: first)
                    try await fixture.session.open(try NotePath("a.md"))

                    await fixture.session.setNotesFolder(makeStore(root: second), folderKey: "second")

                    #expect(
                        fixture.session.historyAvailability
                            == HistoryAvailability(canGoBack: false, canGoForward: false)
                    )
                }
            }
        }

        @MainActor
        final class ReloadLog {
            var reloads: [NoteReload] = []
        }

        private func collectReloads(of session: EditorSession) -> ReloadLog {
            let log = ReloadLog()
            session.onReload = { log.reloads.append($0) }
            return log
        }

        private let noHistory = HistoryAvailability(canGoBack: false, canGoForward: false)

        @Test func goingBackShowsThePreviousNoteAtItsPositionInItsMode() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                fixture.session.openNotesIn = .markdown
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.toggleMode()
                try await fixture.session.open(try NotePath("b.md"))
                let log = collectReloads(of: fixture.session)

                #expect(await fixture.session.goBack() == .opened)

                let reload = try #require(log.reloads.last)
                #expect(reload.selection == .restore(Self.position))
                #expect(reload.mode == .visual)
                #expect(reload.text.contains("# A"))
                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: false, canGoForward: true)
                )
            }
        }

        @Test func goingForwardReturnsToTheNoteLeft() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                _ = await fixture.session.goBack()
                let log = collectReloads(of: fixture.session)

                #expect(await fixture.session.goForward() == .opened)

                #expect(try #require(log.reloads.last).text.contains("# B"))
                #expect(
                    fixture.session.historyAvailability == HistoryAvailability(canGoBack: true, canGoForward: false)
                )
            }
        }

        @Test func aNewVisitAfterGoingBackClearsForward() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                _ = await fixture.session.goBack()

                try await fixture.session.open(try NotePath("plain.md"))

                #expect(!fixture.session.historyAvailability.canGoForward)
            }
        }

        @Test(arguments: [NoteOpenMode.visual, .markdown])
        func anEntryOpensInTheModeItWasLeftInWhenItsBodyWasEmptiedElsewhere(_ left: NoteOpenMode) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                fixture.session.openNotesIn = left == .visual ? .markdown : .visual
                _ = try await fixture.session.open(ref: "a", mode: left)
                #expect(fixture.session.mode == left)
                try await fixture.session.open(try NotePath("b.md"))
                try writeNoteFile("a.md", frontmatter(Self.firstID), in: root, modified: Date())
                try await fixture.store.scan()

                #expect(await fixture.session.goBack() == .opened)

                #expect(fixture.session.mode == left)
            }
        }

        @Test func aPlaceholderEntryOpensByTheSettingOnReturn() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 500), in: root, modified: Self.past)
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                session.openNotesIn = .markdown
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")
                try await session.open(try NotePath("big.md"))
                try await session.open(try NotePath("a.md"))
                try await session.open(try NotePath("big.md"))
                #expect(await session.goBack() == .opened)

                #expect(session.mode == .markdown)
                #expect(session.content != .tooLarge(try NotePath("big.md")))
            }
        }

        @Test func leavingAnUnsavedNewNoteWhileGoingBackPutsItOnForwardByItsID() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.newNote()
                fixture.session.edit("# Fresh\nbody\n", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.goBack() == .opened)

                let created = try #require(
                    try FileManager.default.contentsOfDirectory(atPath: root.path).first { $0.hasPrefix("fresh") }
                )
                let summary = try #require(await fixture.store.summary(at: try NotePath(created)))
                #expect(entries(of: fixture.session).forward?.key == .id(try #require(summary.id)))
            }
        }

        @Test func aNoteRenamedAfterItWasLeftIsFoundByID() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try FileManager.default.moveItem(
                    at: root.appendingPathComponent("a.md"),
                    to: root.appendingPathComponent("renamed.md")
                )
                try await fixture.store.scan()

                #expect(await fixture.session.goBack() == .opened)

                #expect(fixture.session.content == .note(text: "# A\nbody\n", isDirty: false))
            }
        }

        @Test func aTrashedNoteIsSkippedAndTheNextEntryOpens() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("plain.md"))
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                #expect(await fixture.session.trash(try NotePath("a.md")))

                #expect(await fixture.session.goBack() == .opened)

                #expect(fixture.session.content == .note(text: "# Plain\nbody\n", isDirty: false))
                #expect(!fixture.session.historyAvailability.canGoBack)
            }
        }

        @Test func aNoteDeletedOnDiskWhileStillIndexedIsDroppedNotShownAsUnreadable() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("plain.md"))
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try FileManager.default.removeItem(at: root.appendingPathComponent("a.md"))

                #expect(await fixture.session.goBack() == .opened)

                #expect(fixture.session.content == .note(text: "# Plain\nbody\n", isDirty: false))
            }
        }

        @Test func goingBackThroughRevisitedNotesWalksThemInOrder() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("a.md"))

                #expect(await fixture.session.goBack() == .opened)
                #expect(fixture.session.content == .note(text: "# B\nbody\n", isDirty: false))
                #expect(await fixture.session.goBack() == .opened)
                #expect(fixture.session.content == .note(text: "# A\nbody\n", isDirty: false))
                #expect(await fixture.session.goBack() == .nothingToOpen)
            }
        }

        @Test func nothingToOpenWhenTheStacksAreEmpty() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                #expect(await fixture.session.goBack() == .nothingToOpen)
                #expect(await fixture.session.goForward() == .nothingToOpen)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveKeepsBothStacks() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("plain.md"))
                _ = await fixture.session.goBack()
                let before = fixture.session.historyAvailability
                fixture.session.edit("# B\nunsaved\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                #expect(await fixture.session.goBack() == .refused)
                #expect(await fixture.session.goForward() == .refused)

                #expect(fixture.session.historyAvailability == before)
                #expect(fixture.session.banner == .leaveRefused)
            }
        }

        @Test func aTooLargeEntryOpensItsPlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                try writeNoteFile("big.md", String(repeating: "x", count: 500), in: root, modified: Self.past)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")
                try await session.open(try NotePath("big.md"))
                try await session.open(try NotePath("a.md"))

                #expect(await session.goBack() == .opened)

                #expect(session.content == .tooLarge(try NotePath("big.md")))
            }
        }

        @Test func trashingNotesRemovesTheirEntriesByIDAndPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("plain.md"))
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                #expect(await fixture.session.trashCurrent())
                #expect(await fixture.session.trash(try NotePath("a.md")))

                var history = fixture.session.history
                var keys: [NoteHistory.Key] = []
                while let entry = history.take(.back) {
                    keys.append(entry.key)
                }
                #expect(keys == [.path(try NotePath("plain.md"))])
            }
        }

        @Test func thePositionIsReadBeforeTheLeavingSaveSoItMatchesTheSavedText() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                let saved = root.appendingPathComponent("a.md")
                let beforeSave = NotePosition(topOffset: 1, selection: 2..<3)
                let afterSave = NotePosition(topOffset: 90, selection: 91..<92)
                fixture.session.currentPosition = {
                    let text = (try? String(contentsOf: saved, encoding: .utf8)) ?? ""
                    return text.contains("unsaved") ? afterSave : beforeSave
                }
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit(
                    frontmatter(Self.firstID) + "# A\nunsaved\n",
                    revision: fixture.session.reloadRevision
                )

                try await fixture.session.open(try NotePath("b.md"))

                #expect(entries(of: fixture.session).back?.position == beforeSave)
            }
        }

        @Test func removingTheNotesFolderClearsTheHistory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                _ = await fixture.session.goBack()

                await fixture.session.setNotesFolder(nil, folderKey: "none")

                #expect(fixture.session.historyAvailability == noHistory)
            }
        }

        @Test func goingForwardRestoresThePositionAndModeOfTheNoteLeft() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                fixture.session.openNotesIn = .markdown
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                fixture.session.toggleMode()
                _ = await fixture.session.goBack()
                let log = collectReloads(of: fixture.session)

                #expect(await fixture.session.goForward() == .opened)

                let reload = try #require(log.reloads.last)
                #expect(reload.selection == .restore(Self.position))
                #expect(reload.mode == .visual)
            }
        }

        @Test func goingForwardSkipsTrashedAndDeletedNotes() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("plain.md"))
                _ = await fixture.session.goBack()
                _ = await fixture.session.goBack()
                #expect(await fixture.session.trash(try NotePath("b.md")))
                try FileManager.default.removeItem(at: root.appendingPathComponent("plain.md"))

                #expect(await fixture.session.goForward() == .nothingToOpen)
                #expect(!fixture.session.historyAvailability.canGoForward)
            }
        }

        @Test(.enabled(if: getuid() != 0), arguments: [NoteHistory.Direction.back, .forward])
        func aRefusedMoveReturnsTheEntryToItsOwnStack(direction: NoteHistory.Direction) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("plain.md"))
                _ = await fixture.session.goBack()
                let before = entries(of: fixture.session)
                fixture.session.edit(
                    frontmatter(Self.secondID) + "# B\nunsaved\n",
                    revision: fixture.session.reloadRevision
                )
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                let move = direction == .back ? await fixture.session.goBack() : await fixture.session.goForward()

                #expect(move == .refused)
                let after = entries(of: fixture.session)
                #expect(after.back == before.back)
                #expect(after.forward == before.forward)
                #expect(before.back != nil && before.forward != nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func anUnreadableEntryOpensAsAnUnreadablePlaceholder() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("plain.md"))
                try await fixture.session.open(try NotePath("a.md"))
                let file = root.appendingPathComponent("plain.md")
                try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
                defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }

                #expect(await fixture.session.goBack() == .opened)

                #expect(fixture.session.content == .unreadable(try NotePath("plain.md")))
                try await fixture.session.open(try NotePath("b.md"))
                #expect(
                    entries(of: fixture.session).back
                        == .init(key: .path(try NotePath("plain.md")), mode: nil, position: nil)
                )
            }
        }

        @Test func trashingANoteWithADuplicateIDRemovesEntriesOfBothCopiesFromBothStacks() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try writeNoteFile(
                    "b copy.md",
                    frontmatter(Self.secondID) + "# B\nbody\n",
                    in: root,
                    modified: Self.past
                )
                try await fixture.store.scan()
                try await fixture.session.open(try NotePath("b.md"))
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("plain.md"))
                _ = await fixture.session.goBack()
                _ = await fixture.session.goBack()
                try await fixture.session.open(try NotePath("b copy.md"))
                #expect(await fixture.session.trash(try NotePath("b.md")))

                var history = fixture.session.history
                var remaining: [NoteHistory.Key] = []
                for direction in [NoteHistory.Direction.back, .forward] {
                    while let entry = history.take(direction) {
                        remaining.append(entry.key)
                    }
                }
                #expect(!remaining.contains(.id(try #require(NoteID(Self.secondID)))))
                #expect(!remaining.contains(.path(try NotePath("b.md"))))
            }
        }

        @Test func historyIsCappedPerStackAndAvailabilityFollowsIt() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                for index in 0...(NoteHistory.capacity + 1) {
                    try await fixture.session.open(try NotePath(index.isMultiple(of: 2) ? "a.md" : "b.md"))
                }
                var count = 0
                while await fixture.session.goBack() == .opened {
                    count += 1
                }
                #expect(count == NoteHistory.capacity)
                #expect(!fixture.session.historyAvailability.canGoBack)
                #expect(fixture.session.historyAvailability.canGoForward)
            }
        }

        @Test func aSwitchToAnotherFolderClearsTheHistory() async throws {
            try await withTemporaryRoot { first in
                try await withTemporaryRoot { second in
                    let fixture = try await fixture(in: first)
                    try await fixture.session.open(try NotePath("a.md"))
                    try await fixture.session.open(try NotePath("b.md"))

                    await fixture.session.setNotesFolder(makeStore(root: second), folderKey: "second")

                    #expect(fixture.session.historyAvailability == noHistory)
                }
            }
        }

        @Test func choosingTheSameFolderAgainKeepsTheHistory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))

                await fixture.session.setNotesFolder(makeStore(root: root), folderKey: SessionFixture.folderKey)

                #expect(fixture.session.historyAvailability.canGoBack)
            }
        }

        @Test func anUnusableFolderKeepsTheHistory() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await fixture(in: root)
                try await fixture.session.open(try NotePath("a.md"))
                try await fixture.session.open(try NotePath("b.md"))
                let missing = root.appendingPathComponent("missing")

                let result = await fixture.session.setNotesFolder(makeStore(root: missing), folderKey: "missing")

                #expect(result == .unusable)
                #expect(fixture.session.historyAvailability.canGoBack)
            }
        }
    }
#endif
