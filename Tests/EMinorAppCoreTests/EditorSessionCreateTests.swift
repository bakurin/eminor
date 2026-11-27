#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionCreateTests {
        private static let past = Date(timeIntervalSince1970: 1_000)

        private func markdownFiles(in root: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".md") }.sorted()
        }

        private func tags(_ names: String...) throws -> [EMinorCore.Tag] {
            try names.map { try EMinorCore.Tag($0) }
        }

        @Test func createNoteWritesTheHeadingAndTagsAndShowsTheNoteWithTheCursorAtTheEnd() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let indexRevision = fixture.session.indexRevision
                var reloads: [NoteReload] = []
                fixture.session.onReload = { reloads.append($0) }

                try await fixture.session.createNote(title: "Plan Q3", tags: try tags("Work", "a/b"))

                let bytes = try readNoteFile("plan-q3.md", in: root)
                #expect(bytes.contains("tags:"))
                #expect(bytes.contains("Work"))
                #expect(bytes.contains("a/b"))
                expectSameBytes(String(bytes.suffix("# Plan Q3\n".count)), "# Plan Q3\n")
                #expect(try markdownFiles(in: root) == ["plan-q3.md"])
                #expect(fixture.session.content == .note(text: "# Plan Q3\n", isDirty: false))
                #expect(reloads.count == 1)
                #expect(reloads.first?.selection == .end)
                #expect(reloads.first?.text == "# Plan Q3\n")
                #expect(fixture.session.indexRevision > indexRevision)
                #expect(await fixture.store.summary(at: try NotePath("plan-q3.md")) != nil)
                let remembered = try #require(fixture.uiState.lastNote(forFolder: SessionFixture.folderKey))
                #expect(remembered.hasPrefix("id:"))
            }
        }

        @Test func createNoteWithATakenNameAddsASuffixInsteadOfOverwriting() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("plan.md", "# Existing\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.createNote(title: "Plan", tags: [])
                try await fixture.session.createNote(title: "Plan", tags: [])

                #expect(try markdownFiles(in: root) == ["plan-2.md", "plan-3.md", "plan.md"])
                expectSameBytes(try readNoteFile("plan.md", in: root), "# Existing\n")
            }
        }

        @Test(arguments: ["???", "a/b", "../x", "# Heading", String(repeating: "long ", count: 80)])
        func createNoteKeepsTheTitleInsideTheNotesRootAndInTheHeading(title: String) async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                try await fixture.session.createNote(title: title, tags: [])

                let files = try markdownFiles(in: root)
                #expect(files.count == 1)
                let name = try #require(files.first)
                #expect(!name.contains("/"))
                let heading = "# \(title)\n"
                expectSameBytes(String(try readNoteFile(name, in: root).suffix(heading.count)), heading)
                #expect(try markdownFiles(in: root.deletingLastPathComponent()).contains("x.md") == false)
                #expect(fixture.session.content == .note(text: "# \(title)\n", isDirty: false))
            }
        }

        @Test func createNoteWithoutTagsWritesNoFrontmatterTagsKey() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                try await fixture.session.createNote(title: "Plain", tags: [])

                #expect(!(try readNoteFile("plain.md", in: root)).contains("tags:"))
            }
        }

        @Test func shownNoteRevisionBumpsWhenANoteIsCreated() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.shownNoteRevision

                try await fixture.session.createNote(title: "Plan", tags: [])

                #expect(fixture.session.shownNoteRevision == revision + 1)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func shownNoteRevisionStaysWhenACreateFails() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.shownNoteRevision
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                await #expect(throws: CreateNoteError.self) {
                    try await fixture.session.createNote(title: "Plan", tags: [])
                }

                #expect(fixture.session.shownNoteRevision == revision)
            }
        }

        @Test func shownNoteRevisionStaysWhenTheShownNoteIsOpenedAgain() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let revision = fixture.session.shownNoteRevision

                try await fixture.session.openExisting(try NotePath("a.md"))

                #expect(fixture.session.shownNoteRevision == revision)
            }
        }

        @Test func createNoteSavesThePreviousDirtyNoteFirst() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)

                try await fixture.session.createNote(title: "New", tags: [])

                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\nunsaved\n"))
                #expect(try markdownFiles(in: root) == ["a.md", "new.md"])
            }
        }

        @Test func createNoteRemovesAnEmptiedNoteCreatedInThisSession() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("Draft\nbody", revision: revision)
                await fixture.session.waitUntilIdle()
                #expect(try markdownFiles(in: root) == ["draft.md"])
                fixture.session.edit("", revision: revision)

                try await fixture.session.createNote(title: "Other", tags: [])

                #expect(try markdownFiles(in: root) == ["other.md"])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func createNoteWithAPreviousNoteThatCannotBeSavedTrashesTheNewFileAndStaysOnThePreviousNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("sub/a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                let subfolder = root.appendingPathComponent("sub")
                try makeReadOnly(subfolder)
                defer { restorePermissions(subfolder) }
                let indexRevision = fixture.session.indexRevision

                await #expect(throws: CreateNoteError.leave(.couldNotSave)) {
                    try await fixture.session.createNote(title: "New", tags: [])
                }

                #expect(fixture.session.banner == .leaveRefused)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
                #expect(try markdownFiles(in: root).isEmpty)
                #expect(noteFileExists(".trash/new.md", in: root))
                #expect(await fixture.store.summary(at: try NotePath("new.md")) == nil)
                #expect(fixture.session.indexRevision > indexRevision)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveWhoseTrashFailsLeavesTheNewFileListedAndBumpsTheIndexRevision() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# A\n", in: root, modified: Self.past)
                try Data().write(to: root.appendingPathComponent(".trash"))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("sub/a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                let subfolder = root.appendingPathComponent("sub")
                try makeReadOnly(subfolder)
                defer { restorePermissions(subfolder) }
                let indexRevision = fixture.session.indexRevision

                await #expect(throws: CreateNoteError.leave(.couldNotSave)) {
                    try await fixture.session.createNote(title: "New", tags: [])
                }

                #expect(try markdownFiles(in: root) == ["new.md"])
                #expect(await fixture.store.summary(at: try NotePath("new.md")) != nil)
                #expect(fixture.session.indexRevision > indexRevision)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aStoreFailureLeavesThePreviousNoteUnchanged() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))
                let revision = fixture.session.reloadRevision
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                var failure: CreateNoteError?
                do throws(CreateNoteError) {
                    try await fixture.session.createNote(title: "New", tags: [])
                } catch {
                    failure = error
                }

                guard case .store = failure else {
                    Issue.record("expected a store failure, got \(String(describing: failure))")
                    return
                }
                #expect(fixture.session.content == .note(text: "# A\n", isDirty: false))
                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.banner == nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedCreateWritesNoCopyOfANoteDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appendingPathComponent("a.md"))
                #expect(await fixture.session.saveNow() == false)
                #expect(fixture.session.banner == .deletedElsewhere)
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                var failure: CreateNoteError?
                do throws(CreateNoteError) {
                    try await fixture.session.createNote(title: "New", tags: [])
                } catch {
                    failure = error
                }

                guard case .store = failure else {
                    Issue.record("expected a store failure, got \(String(describing: failure))")
                    return
                }
                #expect(fixture.session.banner == .deletedElsewhere)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
                #expect(try markdownFiles(in: root).isEmpty)
            }
        }

        @Test func createNoteWithoutAFolderFailsWithNoFolder() async throws {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())

            await #expect(throws: CreateNoteError.noFolder) {
                try await session.createNote(title: "New", tags: [])
            }
        }
    }

    @MainActor
    @Suite(.serialized)
    struct EditorSessionCreateConcurrencyTests {
        @Test func aCreateRequestedWhileAnAutosaveIsHeldRunsAfterIt() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                try await fixture.session.open(try NotePath("a.md"))
                fixture.session.edit("# A\nautosaved\n", revision: fixture.session.reloadRevision)
                gate.holdNext(.writing)
                fixture.clock.advance(by: .milliseconds(500))
                await gate.waitUntilHeld()

                let creating = Task { try await fixture.session.createNote(title: "New", tags: []) }
                await Task.yield()
                #expect(!noteFileExists("new.md", in: root))
                gate.release()
                try await creating.value

                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\nautosaved\n"))
                #expect(noteFileExists("new.md", in: root))
                #expect(fixture.session.content == .note(text: "# New\n", isDirty: false))
            }
        }
    }
#endif
