#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionExternalChangeTests {
        private static let existing =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let other =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nchanged\n"
        private static let conflictName = "acme (conflict 2100-01-01 00-00).md"
        private static let past = Date(timeIntervalSince1970: 1_000)

        private func markdownFiles(in root: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".md") }.sorted()
        }

        private func openAcme(in root: URL) async throws -> SessionFixture {
            try writeNoteFile("acme.md", Self.existing, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath("acme.md"))
            return fixture
        }

        @Test func aWriteByAnotherProcessToACleanNoteReloadsItOnPanelDidShow() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let revision = fixture.session.reloadRevision
                let reloaded = Mutex(String?.none)
                fixture.session.onReload = { reload in reloaded.withLock { $0 = reload.text } }

                try writeNoteFile("acme.md", Self.other, in: root, modified: Self.past)
                await fixture.session.panelDidShow()

                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
                #expect(fixture.session.reloadRevision == revision + 1)
                #expect(reloaded.withLock { $0 } == "# Acme\nchanged\n")
            }
        }

        @Test func panelDidShowLeavesAnUnchangedNoteAlone() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let revision = fixture.session.reloadRevision

                await fixture.session.panelDidShow()

                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.banner == nil)
            }
        }

        @Test func aWriteToADirtyNoteFollowedBySaveKeepsBothVersionsAndNamesTheConflictNote() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)

                try writeNoteFile("acme.md", Self.other, in: root, modified: Self.past)
                await fixture.session.panelDidShow()
                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
                #expect(await fixture.session.saveNow())

                #expect(fixture.session.banner == .conflictSaved(try NotePath(Self.conflictName)))
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\nmine\n"))
                #expect(try readNoteFile(Self.conflictName, in: root).contains("changed"))
            }
        }

        @Test func prepareToQuitSavesUnsavedEditsAndAllowsQuitting() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.prepareToQuit())
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\nunsaved\n"))
            }
        }

        @Test func aSecondChangeDuringTheConflictSaveKeepsTheTextDirtyAndTheNextEditSavesIt() async throws {
            try await withTemporaryRoot { root in
                let fileAccess = WriteHookFileAccess()
                try writeNoteFile("acme.md", Self.existing, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root, fileAccess: fileAccess)
                try await fixture.session.open(try NotePath("acme.md"))
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)
                try writeNoteFile("acme.md", Self.other, in: root, modified: Self.past)
                let file = root.appending(path: "acme.md", directoryHint: .notDirectory)
                let third = Data((Self.other + "third writer\n").utf8)
                // Writes at the path: the plain save, the conflict read, then the save over the copied version
                fileAccess.run(onWrite: 3, at: file) { try? third.write(to: file) }

                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
                #expect(try markdownFiles(in: root) == ["acme (conflict 2100-01-01 00-00).md", "acme.md"])

                fixture.session.edit("# Acme\nmine again\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.content == .note(text: "# Acme\nmine again\n", isDirty: false))
                #expect(try markdownFiles(in: root).count == 3)
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\nmine again\n"))
            }
        }

        @Test func aNoteMovedByAnotherStoreWhileOpenIsFollowedToItsNewPathWithoutABanner() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md", directoryHint: .notDirectory),
                    to: root.appending(path: "renamed.md", directoryHint: .notDirectory)
                )

                await fixture.session.panelDidShow()
                #expect(fixture.session.banner == nil)
                fixture.session.edit("# Acme\nafter the move\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                #expect(try markdownFiles(in: root) == ["renamed.md"])
                #expect(try readNoteFile("renamed.md", in: root).hasSuffix("# Acme\nafter the move\n"))
                #expect(fixture.session.banner == nil)
            }
        }

        private func moveAcme(to name: String, in root: URL, contents: String? = nil) throws {
            let destination = root.appending(path: name, directoryHint: .notDirectory)
            try FileManager.default.moveItem(
                at: root.appending(path: "acme.md", directoryHint: .notDirectory),
                to: destination
            )
            if let contents {
                try Data(contents.utf8).write(to: destination)
            }
        }

        @Test func aDirtyNoteMovedWithoutChangesIsFollowedAndSavedAtItsNewPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)
                try moveAcme(to: "renamed.md", in: root)

                await fixture.session.panelDidShow()
                #expect(fixture.session.banner == nil)
                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
                #expect(await fixture.session.saveNow())

                #expect(try markdownFiles(in: root) == ["renamed.md"])
                #expect(try readNoteFile("renamed.md", in: root).hasSuffix("# Acme\nmine\n"))
            }
        }

        @Test func aDirtyNoteMovedAndChangedKeepsBothVersions() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)
                try moveAcme(to: "renamed.md", in: root, contents: Self.other)

                await fixture.session.panelDidShow()

                #expect(fixture.session.banner == .deletedElsewhere)
                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
                #expect(try readNoteFile("renamed.md", in: root) == Self.other)

                #expect(await fixture.session.saveAsNewNote())

                #expect(try readNoteFile("renamed.md", in: root) == Self.other)
                let files = try markdownFiles(in: root).filter { $0 != "renamed.md" }
                #expect(files.count == 1)
                #expect(try readNoteFile(files[0], in: root).hasSuffix("# Acme\nmine\n"))
            }
        }

        @Test func aCleanNoteMovedAndChangedShowsTheMovedVersion() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try moveAcme(to: "renamed.md", in: root, contents: Self.other)

                await fixture.session.panelDidShow()

                #expect(fixture.session.banner == nil)
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aCleanNoteThatGrowsPastTheLimitBecomesTheTooLargePlaceholder() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let big = Self.existing + String(repeating: "x", count: 1_048_576)
                try writeNoteFile("acme.md", big, in: root, modified: Self.past)

                await fixture.session.panelDidShow()

                #expect(fixture.session.content == .tooLarge(try NotePath("acme.md")))
            }
        }

        @Test func aCleanNoteThatTurnsInvalidUTF8BecomesTheUnreadablePlaceholder() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try writeNoteFile("acme.md", Data([0xFF, 0xFE, 0x41]), in: root, modified: Self.past)

                await fixture.session.panelDidShow()

                #expect(fixture.session.content == .unreadable(try NotePath("acme.md")))
            }
        }

        @Test func aPlaceholderGivesWayToTheNoteOnceItsFileReadsCleanAgain() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try writeNoteFile("acme.md", Data([0xFF, 0xFE, 0x41]), in: root, modified: Self.past)
                await fixture.session.panelDidShow()

                try writeNoteFile("acme.md", Self.other, in: root, modified: Self.past)
                await fixture.session.panelDidShow()

                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aDirtyNoteKeepsItsTextWhenTheFileGrowsPastTheLimitOrTurnsInvalid() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)

                try writeNoteFile(
                    "acme.md",
                    Self.existing + String(repeating: "x", count: 1_048_576),
                    in: root,
                    modified: Self.past
                )
                await fixture.session.panelDidShow()
                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))

                try writeNoteFile("acme.md", Data([0xFF, 0xFE, 0x41]), in: root, modified: Self.past)
                await fixture.session.panelDidShow()
                #expect(fixture.session.content == .note(text: "# Acme\nmine\n", isDirty: true))
            }
        }

        @Test func aDeletedFileIsDetectedOnPanelDidShowAndSaveAsNewNoteWritesTheText() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nprecious\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))

                await fixture.session.panelDidShow()

                #expect(fixture.session.banner == .deletedElsewhere)
                #expect(fixture.session.content == .note(text: "# Acme\nprecious\n", isDirty: true))
                #expect(try markdownFiles(in: root).isEmpty)

                #expect(await fixture.session.saveAsNewNote())

                #expect(fixture.session.banner == nil)
                #expect(fixture.session.content == .note(text: "# Acme\nprecious\n", isDirty: false))
                let files = try markdownFiles(in: root)
                #expect(files.count == 1)
                #expect(try readNoteFile(files[0], in: root).hasSuffix("# Acme\nprecious\n"))
            }
        }

        @Test(arguments: [true, false])
        func trashingADeletedNoteKeepsItsTextInTheTrash(isDetectedFirst: Bool) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nprecious\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                if isDetectedFirst {
                    await fixture.session.panelDidShow()
                    #expect(fixture.session.banner == .deletedElsewhere)
                }

                #expect(await fixture.session.trashCurrent())

                #expect(try markdownFiles(in: root).isEmpty)
                let trashed = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: ".trash").path)
                #expect(trashed.count == 1)
                #expect(try readNoteFile(".trash/\(trashed[0])", in: root).hasSuffix("# Acme\nprecious\n"))
                #expect(fixture.session.content == .note(text: "", isDirty: false))
            }
        }

        @Test(arguments: [("# Acme\nprecious\n", true), (" \n", false)])
        func canTrashCurrentOfADeletedNoteDependsOnItsText(text: String, expected: Bool) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit(text, revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                await fixture.session.panelDidShow()
                #expect(fixture.session.banner == .deletedElsewhere)

                #expect(fixture.session.canTrashCurrent == expected)
            }
        }

        enum Leave: CaseIterable {
            case openOther
            case newNote
            case quit
        }

        func leave(_ way: Leave, _ session: EditorSession) async throws {
            switch way {
            case .openOther:
                try await session.open(try NotePath("a.md"))
            case .newNote:
                try await session.newNote()
            case .quit:
                #expect(await session.prepareToQuit())
            }
        }

        @Test(arguments: Leave.allCases)
        func leavingADeletedNoteWithUnsavedEditsWritesTheTextAsANewNote(way: Leave) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                await fixture.session.panelDidShow()

                try await leave(way, fixture.session)

                let files = try markdownFiles(in: root).filter { $0 != "a.md" }
                #expect(files.count == 1)
                #expect(try readNoteFile(files[0], in: root).hasSuffix("# Acme\nunsaved\n"))
            }
        }

        @Test(arguments: Leave.allCases)
        func leavingADeletedNoteWithoutUnsavedEditsWritesNothing(way: Leave) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = try await openAcme(in: root)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))
                await fixture.session.panelDidShow()
                #expect(fixture.session.banner == .deletedElsewhere)

                try await leave(way, fixture.session)

                #expect(try markdownFiles(in: root) == ["a.md"])
            }
        }

        @Test(arguments: ["0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77", "3b5e2c1d4a77", "4a77"])
        func openByRefFindsANoteWrittenAfterTheLastScan(ref: String) async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try writeNoteFile("fresh.md", Self.existing, in: root, modified: Self.past)

                let opened = try await fixture.session.open(ref: ref)

                #expect(opened.path == (try NotePath("fresh.md")))
                #expect(opened.id == NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"))
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func openByRefWithAnUnknownRefThrowsAfterOneRescan() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                await #expect(throws: OpenError.store(.unknownRef("ffffffff"))) {
                    try await fixture.session.open(ref: "ffffffff")
                }
            }
        }

        @Test func openByRefWithoutAFolderThrowsNoFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await #expect(throws: OpenError.noFolder) {
                try await session.open(ref: "abcd")
            }
        }

        @Test func aNoteOverTheLimitOpensAsTooLarge() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                try writeNoteFile(
                    "big.md",
                    "# Big\n" + String(repeating: "x", count: 1_048_576),
                    in: root,
                    modified: Self.past
                )
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("big.md"))

                #expect(fixture.session.content == .tooLarge(try NotePath("big.md")))
            }
        }

        @Test func aNoteThatIsNotUTF8OpensAsUnreadable() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", Data([0xFF, 0xFE, 0x41]), in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try NotePath("bad.md"))

                #expect(fixture.session.content == .unreadable(try NotePath("bad.md")))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aReadOnlyFolderGivesSaveFailedAndTheNextEditAfterFixingItSaves() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\none\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)

                #expect(await fixture.session.saveNow() == false)
                #expect(fixture.session.banner == .saveFailed)
                #expect(fixture.session.content == .note(text: "# Acme\none\n", isDirty: true))

                restorePermissions(root)
                fixture.session.edit("# Acme\ntwo\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()

                #expect(fixture.session.banner == nil)
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("# Acme\ntwo\n"))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func withAReadOnlyFolderLeavingIsRefusedAndTheNoteStaysOpen() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)

                await #expect(throws: LeaveError.couldNotSave) {
                    try await fixture.session.open(try NotePath("a.md"))
                }
                #expect(fixture.session.banner == .leaveRefused)
                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: true))

                try await withTemporaryRoot { otherRoot in
                    let otherStore = makeStore(root: otherRoot)
                    #expect(await fixture.session.setNotesFolder(otherStore, folderKey: "other") == .refused)
                    #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: true))
                }
                #expect(await fixture.session.prepareToQuit() == false)
            }
        }
    }
#endif
