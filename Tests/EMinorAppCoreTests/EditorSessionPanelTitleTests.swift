#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionPanelTitleTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let frontmatter =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n"

        private func writeNote(_ name: String, body: String, in root: URL) throws {
            try writeNoteFile(name, Self.frontmatter + body, in: root, modified: Self.past)
        }

        @Test func isEmptyBeforeAFolderIsSet() {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())

            #expect(session.panelTitle == .empty)
        }

        @Test func isEmptyWithoutAFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "")

            #expect(session.content == .noFolder)
            #expect(session.panelTitle == .empty)
        }

        @Test func aNewEmptyNoteIsNamedNewNote() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                #expect(fixture.session.panelTitle == .newNote)
            }
        }

        @Test func typingAHeadingIntoANewNoteNamesItAtOnceBeforeAnySave() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                fixture.session.edit("# Plan", revision: fixture.session.reloadRevision)

                #expect(fixture.session.panelTitle == .text("Plan"))
                let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(files.isEmpty)
            }
        }

        @Test func anOpenedNoteIsNamedByItsHeadingAndFollowsEditsWithoutSaving() async throws {
            try await withTemporaryRoot { root in
                try writeNote("acme.md", body: "# Acme\n", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                #expect(fixture.session.panelTitle == .text("Acme"))

                fixture.session.edit("# Acme Corp\n", revision: fixture.session.reloadRevision)

                #expect(fixture.session.panelTitle == .text("Acme Corp"))
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\n"))
            }
        }

        @Test func anOpenedNoteWithoutATitleLineIsNamedByItsFilenameStem() async throws {
            try await withTemporaryRoot { root in
                try writeNote("acme.md", body: "\n  \n#\n", in: root)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("acme.md"))

                #expect(fixture.session.panelTitle == .text("acme"))
            }
        }

        @Test func aNewNoteWhoseFileExistsFallsBackToItsFilenameStemWhenItsTextIsCleared() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                fixture.session.edit("Scratch\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                fixture.session.edit("", revision: fixture.session.reloadRevision)

                #expect(fixture.session.panelTitle == .text("scratch"))
            }
        }

        @Test func aNoteDeletedElsewhereKeepsItsFilenameStem() async throws {
            try await withTemporaryRoot { root in
                try writeNote("acme.md", body: "# Acme\n", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                fixture.session.edit("\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))

                await fixture.session.panelDidShow()

                #expect(fixture.session.banner == .deletedElsewhere)
                #expect(fixture.session.panelTitle == .text("acme"))
            }
        }

        @Test func aTooLargeNoteIsNamedByItsFilenameStem() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                try await session.open(try NotePath("big.md"))

                #expect(session.content == .tooLarge(try NotePath("big.md")))
                #expect(session.panelTitle == .text("big"))
            }
        }

        @Test func anUnreadableNoteIsNamedByItsFilenameStem() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", Data([0xFF, 0xFE, 0x41]), in: root)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("bad.md"))

                #expect(fixture.session.content == .unreadable(try NotePath("bad.md")))
                #expect(fixture.session.panelTitle == .text("bad"))
            }
        }

        @Test func openingAnotherNoteSwitchesTheTitle() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# First\n", in: root, modified: Self.past)
                try writeNoteFile("b.md", "# Second\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("a.md"))
                #expect(fixture.session.panelTitle == .text("First"))
                try await fixture.session.open(try NotePath("b.md"))

                #expect(fixture.session.panelTitle == .text("Second"))
            }
        }

        // The observed state must change even when `content` stays equal, which the editor's title depends on

        @Test func switchingBetweenTwoEmptyBodyNotesNotifiesObservers() async throws {
            try await withTemporaryRoot { root in
                try writeNote("a.md", body: "", in: root)
                try writeNoteFile("b.md", "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78\n---\n", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))

                let didChange = try await panelTitleChanges(of: fixture.session) {
                    try await fixture.session.open(try NotePath("b.md"))
                }

                #expect(didChange)
                #expect(fixture.session.panelTitle == .text("b"))
            }
        }

        @Test func trashingAnEmptyBodyNoteNotifiesObservers() async throws {
            try await withTemporaryRoot { root in
                try writeNote("a.md", body: "", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))
                #expect(fixture.session.panelTitle == .text("a"))

                let didChange = await panelTitleChanges(of: fixture.session) {
                    #expect(await fixture.session.trashCurrent())
                }

                #expect(didChange)
                #expect(fixture.session.panelTitle == .newNote)
            }
        }

        @Test func startingANewNoteFromAnEmptyBodyNoteNotifiesObservers() async throws {
            try await withTemporaryRoot { root in
                try writeNote("a.md", body: "", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))

                let didChange = try await panelTitleChanges(of: fixture.session) {
                    try await fixture.session.newNote()
                }

                #expect(didChange)
                #expect(fixture.session.panelTitle == .newNote)
            }
        }

        @Test func anEmptyBodyNoteMovedElsewhereAndFollowedNotifiesObservers() async throws {
            try await withTemporaryRoot { root in
                try writeNote("a.md", body: "", in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))
                try FileManager.default.moveItem(
                    at: root.appending(path: "a.md", directoryHint: .notDirectory),
                    to: root.appending(path: "moved.md", directoryHint: .notDirectory)
                )

                let didChange = await panelTitleChanges(of: fixture.session) {
                    await fixture.session.panelDidShow()
                }

                #expect(didChange)
                #expect(fixture.session.panelTitle == .text("moved"))
            }
        }
    }
#endif
