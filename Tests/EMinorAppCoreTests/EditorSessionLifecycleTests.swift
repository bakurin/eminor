#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionLifecycleTests {
        private static let existing =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"

        private func markdownFiles(in root: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".md") }.sorted()
        }

        @Test func leavingANewNoteNeverTypedIntoWritesNothing() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("a.md"))

                #expect(try markdownFiles(in: root) == ["a.md"])
            }
        }

        @Test func leavingANoteCreatedInThisSessionAndThenEmptiedRemovesItsFile() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("Draft\nbody", revision: revision)
                await fixture.session.waitUntilIdle()
                #expect(try markdownFiles(in: root) == ["a.md", "draft.md"])

                fixture.session.edit("", revision: revision)
                try await fixture.session.open(try NotePath("a.md"))

                #expect(try markdownFiles(in: root) == ["a.md"])
                #expect(await fixture.store.summary(at: try NotePath("draft.md")) == nil)
            }
        }

        @Test func leavingAnExistingNoteEmptiedByTheUserKeepsTheFileEmptyWithItsFrontmatter() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))

                fixture.session.edit("", revision: fixture.session.reloadRevision)
                try await fixture.session.open(try NotePath("b.md"))

                let text = try readNoteFile("acme.md", in: root)
                #expect(text.hasPrefix("---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\n"))
                #expect(text.hasSuffix("---\n"))
            }
        }

        @Test func leavingANewNoteWithTextSavesItFirst() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                fixture.session.edit("Unfinished thought", revision: fixture.session.reloadRevision)

                try await fixture.session.open(try NotePath("a.md"))

                #expect(try markdownFiles(in: root) == ["a.md", "unfinished-thought.md"])
            }
        }

        @Test func trashCurrentMovesTheFileToTheTrashAndShowsANewEmptyNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                fixture.session.edit("# Acme\nlast words", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.trashCurrent())

                #expect(!noteFileExists("acme.md", in: root))
                #expect(try readNoteFile(".trash/acme.md", in: root).hasSuffix("---\n# Acme\nlast words"))
                #expect(fixture.session.content == .note(text: "", isDirty: false))
            }
        }

        @Test func trashCurrentOnALoadedNoteEditedToWhitespaceMovesTheFileToTheTrash() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                fixture.session.edit(" \n", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.trashCurrent())

                #expect(!noteFileExists("acme.md", in: root))
                #expect(noteFileExists(".trash/acme.md", in: root))
                #expect(fixture.session.content == .note(text: "", isDirty: false))
            }
        }

        @Test func trashCurrentOnAnUnsavedNewNoteWithTextKeepsTheTextInTheTrash() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                fixture.session.edit("Scratch", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.trashCurrent())

                let trashed = try readNoteFile(".trash/scratch.md", in: root)
                #expect(try markdownFiles(in: root).isEmpty)
                #expect(trashed.hasSuffix("Scratch"))
                #expect(fixture.session.content == .note(text: "", isDirty: false))
            }
        }

        @Test func trashCurrentOnAnEmptyNewNoteWritesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                fixture.session.edit("  \n", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.trashCurrent())

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries.isEmpty)
                #expect(fixture.session.content == .note(text: "", isDirty: false))
            }
        }

        enum TrashableState: CaseIterable {
            case newEmpty
            case newWhitespace
            case newWithText
            case loaded
            case loadedThenEmptied
            case loadedThenWhitespace

            var expected: Bool {
                switch self {
                case .newEmpty, .newWhitespace: false
                case .newWithText, .loaded, .loadedThenEmptied, .loadedThenWhitespace: true
                }
            }
        }

        @Test(arguments: TrashableState.allCases)
        func canTrashCurrentIsTrueOnlyWhenThereIsSomethingToTrash(state: TrashableState) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                let session = fixture.session
                switch state {
                case .newEmpty:
                    break
                case .newWhitespace:
                    session.edit("  \n", revision: session.reloadRevision)
                case .newWithText:
                    session.edit("Scratch", revision: session.reloadRevision)
                case .loaded:
                    try await session.open(try NotePath("acme.md"))
                case .loadedThenEmptied:
                    try await session.open(try NotePath("acme.md"))
                    session.edit("", revision: session.reloadRevision)
                case .loadedThenWhitespace:
                    try await session.open(try NotePath("acme.md"))
                    session.edit(" \n", revision: session.reloadRevision)
                }

                #expect(session.canTrashCurrent == state.expected)
            }
        }

        @Test func canTrashCurrentIsFalseAfterTrashingShowsTheNewEmptyNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                #expect(fixture.session.canTrashCurrent)

                #expect(await fixture.session.trashCurrent())

                #expect(!fixture.session.canTrashCurrent)
            }
        }

        @Test func canTrashCurrentIsFalseWhileLoadingAndWithoutAFolder() async throws {
            try await withTemporaryRoot { root in
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
                #expect(session.content == .loading)
                #expect(!session.canTrashCurrent)

                await session.setNotesFolder(nil, folderKey: "")

                #expect(session.content == .noFolder)
                #expect(!session.canTrashCurrent)
            }
        }

        @Test func canTrashCurrentIsFalseForANoteOverTheSizeLimit() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                try await session.open(try NotePath("big.md"))

                #expect(!session.canTrashCurrent)
            }
        }

        @Test func setNotesFolderWithAFolderThatCannotBeScannedShowsNoFolder() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                await fixture.session.setNotesFolder(nil, folderKey: "")
                let missing = makeStore(root: root.appending(path: "missing", directoryHint: .isDirectory))

                #expect(await fixture.session.setNotesFolder(missing, folderKey: "missing") == .unusable)

                #expect(fixture.session.content == .noFolder)
            }
        }

        @Test func setNotesFolderWithAFolderThatCannotBeScannedKeepsTheCurrentFolder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("one.md", "# One\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("one.md"))
                let missing = makeStore(root: root.appending(path: "missing", directoryHint: .isDirectory))

                #expect(await fixture.session.setNotesFolder(missing, folderKey: "missing") == .unusable)

                #expect(fixture.session.content == .note(text: "# One\n", isDirty: false))
                #expect(await fixture.session.trashCurrent())
                #expect(noteFileExists("one.md", in: root) == false)
            }
        }

        @Test func setNotesFolderWithNilShowsNoFolder() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                #expect(await fixture.session.setNotesFolder(nil, folderKey: "") == .switched)

                #expect(fixture.session.content == .noFolder)
            }
        }

        @Test func openLastOrNewReopensTheRememberedNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                fixture.session.edit("# Acme\nedited", revision: fixture.session.reloadRevision)
                await fixture.session.saveNow()

                let other = EditorSession(clock: ManualClock(), uiState: fixture.uiState)
                await other.setNotesFolder(makeStore(root: root), folderKey: SessionFixture.folderKey)

                #expect(other.content == .note(text: "# Acme\nedited", isDirty: false))
            }
        }

        @Test func openLastOrNewFallsBackToANewNoteWhenTheRememberedNoteIsGone() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme.md"))
                try FileManager.default.removeItem(at: root.appending(component: "acme.md"))

                let other = EditorSession(clock: ManualClock(), uiState: fixture.uiState)
                await other.setNotesFolder(makeStore(root: root), folderKey: SessionFixture.folderKey)

                #expect(other.content == .note(text: "", isDirty: false))
            }
        }

        @Test func setNotesFolderSavesTheOpenNoteThenOpensTheNewFoldersLastNote() async throws {
            try await withTemporaryRoot { first in
                try await withTemporaryRoot { second in
                    try writeNoteFile("one.md", "# One\n", in: first, modified: Date(timeIntervalSince1970: 1_000))
                    try writeNoteFile("two.md", "# Two\n", in: second, modified: Date(timeIntervalSince1970: 1_000))
                    let fixture = await SessionFixture(root: first)
                    try await fixture.session.open(try NotePath("one.md"))
                    let secondStore = makeStore(root: second)
                    fixture.uiState.setLastNote("path:two.md", forFolder: "second")

                    fixture.session.edit("# One\nedited", revision: fixture.session.reloadRevision)
                    let applied = await fixture.session.setNotesFolder(secondStore, folderKey: "second")

                    #expect(applied == .switched)
                    #expect(try readNoteFile("one.md", in: first).hasSuffix("# One\nedited"))
                    #expect(fixture.session.content == .note(text: "# Two\n", isDirty: false))
                }
            }
        }
    }
#endif
