#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionTagTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let acme =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let acmeWithOtherBody =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nchanged\n"
        private static let tagged =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\ntags:\n  - keep\n---\n# Acme\n"

        private func tags(_ names: String...) throws -> [EMinorCore.Tag] {
            try names.map { try EMinorCore.Tag($0) }
        }

        private func markdownFiles(in root: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".md") }.sorted()
        }

        private func modificationDate(of name: String, in root: URL) throws -> Date? {
            try FileManager.default.attributesOfItem(atPath: root.appending(path: name).path)[.modificationDate]
                as? Date
        }

        private func openNote(
            _ name: String,
            _ text: String,
            in root: URL,
            fileAccess: some FileAccessCoordinating = PassThroughFileAccess()
        ) async throws -> SessionFixture {
            try writeNoteFile(name, text, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root, fileAccess: fileAccess)
            try await fixture.session.open(try NotePath(name))
            return fixture
        }

        // MARK: Open note

        @Test func tagsOfTheOpenNoteAreWrittenTogetherWithItsUnsavedText() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setTags(try tags("Work", "a/b"), of: try NotePath("acme.md"))

                let bytes = try readNoteFile("acme.md", in: root)
                #expect(bytes.contains("Work"))
                #expect(bytes.contains("a/b"))
                #expect(bytes.hasSuffix("# Acme\nunsaved\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: false))
                #expect(fixture.session.indexRevision > indexRevision)
                let summary = try #require(await fixture.store.summary(at: try NotePath("acme.md")))
                #expect(summary.tags.map(\.name) == ["Work", "a/b"])
            }
        }

        @Test func emptyTagsRemoveTheTagsOfAnotherNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("other.md", Self.tagged, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.setTags([], of: try NotePath("other.md"))

                #expect(!(try readNoteFile("other.md", in: root)).contains("keep"))
                let summary = try #require(await fixture.store.summary(at: try NotePath("other.md")))
                #expect(summary.tags.isEmpty)
            }
        }

        @Test func emptyTagsRemoveTheTagsOfTheOpenNoteAndKeepItsText() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.tagged, in: root)

                try await fixture.session.setTags([], of: try NotePath("acme.md"))

                #expect(!(try readNoteFile("acme.md", in: root)).contains("keep"))
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test func unchangedTagsWriteNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.tagged, in: root)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setTags(try tags("keep"), of: try NotePath("acme.md"))

                expectSameBytes(try readNoteFile("acme.md", in: root), Self.tagged)
                #expect(try modificationDate(of: "acme.md", in: root) == Self.past)
                #expect(fixture.session.indexRevision == indexRevision)
            }
        }

        @Test func aNoteWithoutFrontmatterGetsABlockAndAnIDThatIsRemembered() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("plain.md", "# Plain\n", in: root)
                #expect(fixture.uiState.lastNote(forFolder: SessionFixture.folderKey)?.hasPrefix("path:") == true)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("plain.md"))

                let bytes = try readNoteFile("plain.md", in: root)
                #expect(bytes.hasPrefix("---\n"))
                #expect(bytes.contains("id:"))
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("# Plain\n"))
                #expect(fixture.uiState.lastNote(forFolder: SessionFixture.folderKey)?.hasPrefix("id:") == true)
            }
        }

        @Test func anEmptiedSessionNoteThatWasTaggedIsKeptWhenLeft() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("Draft\nbody", revision: revision)
                await fixture.session.waitUntilIdle()
                fixture.session.edit("", revision: revision)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("draft.md"))
                try await fixture.session.newNote()

                #expect(try markdownFiles(in: root) == ["draft.md"])
                #expect(try readNoteFile("draft.md", in: root).contains("work"))
            }
        }

        @Test func aCleanNoteChangedElsewhereIsReloadedFirstAndTaggedWithoutAConflict() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                try writeNoteFile("acme.md", Self.acmeWithOtherBody, in: root, modified: Self.past)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("acme.md"))

                let bytes = try readNoteFile("acme.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("# Acme\nchanged\n"))
                #expect(try markdownFiles(in: root) == ["acme.md"])
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test(arguments: [false, true])
        func aNoteDeletedElsewhereCannotBeTagged(isDirty: Bool) async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                if isDirty {
                    fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                }
                try FileManager.default.removeItem(at: root.appending(path: "acme.md"))

                await #expect(throws: NoteMetadataEditError.notFound) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("acme.md"))
                }

                #expect(try markdownFiles(in: root).isEmpty)
            }
        }

        @Test func anOpenNoteWithInvalidFrontmatterIsNotTagged() async throws {
            try await withTemporaryRoot { root in
                let text = "---\nid: nope\n---\n# Broken\n"
                let fixture = try await openNote("broken.md", text, in: root)

                await #expect(throws: NoteMetadataEditError.frontmatterInvalid) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("broken.md"))
                }

                expectSameBytes(try readNoteFile("broken.md", in: root), text)
            }
        }

        // MARK: Open note changed by the check

        @Test func aCleanNoteThatGrewPastTheLimitElsewhereShowsItsPlaceholderAndIsStillTagged() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                let large = Self.acme + String(repeating: "x", count: 1_100_000) + "\n"
                try writeNoteFile("acme.md", large, in: root, modified: Self.past)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("acme.md"))

                #expect(fixture.session.content == .tooLarge(try NotePath("acme.md")))
                let bytes = try readNoteFile("acme.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("xxxx\n"))
            }
        }

        @Test func aDirtyNoteRenamedElsewhereIsFollowedAndTheTagsLandInTheRenamedFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md"),
                    to: root.appending(path: "renamed.md")
                )

                try await fixture.session.setTags(try tags("work"), of: try NotePath("renamed.md"))

                let bytes = try readNoteFile("renamed.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("# Acme\nunsaved\n"))
                #expect(fixture.session.banner == nil)
                #expect(try markdownFiles(in: root) == ["renamed.md"])
            }
        }

        // MARK: Open note failures

        @Test(.enabled(if: getuid() != 0))
        func aDirtyNoteWhoseTextCannotBeSavedIsNotTagged() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("sub/acme.md", Self.acme, in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                let folder = root.appending(path: "sub")
                try makeReadOnly(folder)
                defer { restorePermissions(folder) }

                await #expect(throws: NoteMetadataEditError.couldNotSave) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("sub/acme.md"))
                }

                expectSameBytes(try readNoteFile("sub/acme.md", in: root), Self.acme)
                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: true))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedTagWriteLeavesTheNoteCleanAndALaterAutosaveWritesNoTagsAndARetryWritesThem() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("sub/acme.md", Self.acme, in: root)
                let path = try NotePath("sub/acme.md")
                let folder = root.appending(path: "sub")
                try makeReadOnly(folder)

                await #expect(throws: NoteMetadataEditError.couldNotSave) {
                    try await fixture.session.setTags(try tags("work"), of: path)
                }

                restorePermissions(folder)
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
                expectSameBytes(try readNoteFile("sub/acme.md", in: root), Self.acme)

                fixture.session.edit("# Acme\ntyped\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()
                let afterAutosave = try readNoteFile("sub/acme.md", in: root)
                #expect(afterAutosave.hasSuffix("# Acme\ntyped\n"))
                #expect(!afterAutosave.contains("work"))

                try await fixture.session.setTags(try tags("work"), of: path)

                #expect(try readNoteFile("sub/acme.md", in: root).contains("work"))
            }
        }

        @Test func aWriterChangingTheFileInsideTheTagWriteCausesAConflictAndKeepsItsVersion() async throws {
            try await withTemporaryRoot { root in
                let fileAccess = WriteHookFileAccess()
                let fixture = try await openNote("acme.md", Self.acme, in: root, fileAccess: fileAccess)
                let file = root.appending(path: "acme.md", directoryHint: .notDirectory)
                let other = Data(Self.acmeWithOtherBody.utf8)
                fileAccess.run(onWrite: 1, at: file) { try? other.write(to: file) }

                await #expect(throws: NoteMetadataEditError.conflict) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("acme.md"))
                }

                expectSameBytes(try readNoteFile("acme.md", in: root), Self.acmeWithOtherBody)
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
                #expect(try markdownFiles(in: root) == ["acme.md"])
            }
        }

        // MARK: Other note

        @Test func anotherNoteGetsTheTagsAndKeepsItsBodyAndUnknownKeysByteForByte() async throws {
            try await withTemporaryRoot { root in
                let text =
                    "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a88\nweird:   [1,  2]\ncreated: 2026-01-01T00:00:00Z\n---\n# Other\r\nbody  \n"
                try writeNoteFile("other.md", text, in: root, modified: Self.past)
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                let indexRevision = fixture.session.indexRevision
                let content = fixture.session.content

                try await fixture.session.setTags(try tags("work"), of: try NotePath("other.md"))

                let bytes = try readNoteFile("other.md", in: root)
                #expect(bytes.contains("weird:   [1,  2]\n"))
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("---\n# Other\r\nbody  \n"))
                expectSameBytes(try readNoteFile("acme.md", in: root), Self.acme)
                #expect(fixture.session.content == content)
                #expect(fixture.session.indexRevision > indexRevision)
            }
        }

        @Test func aNoteOverTheEditorsLimitIsTagged() async throws {
            try await withTemporaryRoot { root in
                let large = Self.acme + String(repeating: "x", count: 1_100_000) + "\n"
                try writeNoteFile("large.md", large, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("large.md"))

                let bytes = try readNoteFile("large.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("xxxx\n"))
            }
        }

        @Test func unchangedTagsOfAnotherNoteWriteNothing() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("other.md", Self.tagged, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setTags(try tags("keep"), of: try NotePath("other.md"))

                expectSameBytes(try readNoteFile("other.md", in: root), Self.tagged)
                #expect(try modificationDate(of: "other.md", in: root) == Self.past)
                #expect(fixture.session.indexRevision == indexRevision)
            }
        }

        @Test func aMissingFileCannotBeTagged() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                await #expect(throws: NoteMetadataEditError.notFound) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("missing.md"))
                }
            }
        }

        @Test func withoutAFolderEveryNoteIsNotFound() async throws {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())

            await #expect(throws: NoteMetadataEditError.notFound) {
                try await session.setTags(try tags("work"), of: try NotePath("a.md"))
            }
        }

        @Test func aFileThatIsNotUTF8IsUnreadable() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x00, 0x41]), in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                await #expect(throws: NoteMetadataEditError.unreadable) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("binary.md"))
                }
            }
        }

        @Test func anotherNoteWithInvalidFrontmatterIsNotTagged() async throws {
            try await withTemporaryRoot { root in
                let text = "---\nid: nope\n---\n# Broken\n"
                try writeNoteFile("broken.md", text, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                await #expect(throws: NoteMetadataEditError.frontmatterInvalid) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("broken.md"))
                }

                expectSameBytes(try readNoteFile("broken.md", in: root), text)
            }
        }

        @Test func aWriterChangingAnotherNoteBetweenLoadAndSaveCausesAConflict() async throws {
            try await withTemporaryRoot { root in
                let fileAccess = WriteHookFileAccess()
                try writeNoteFile("other.md", Self.acme, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root, fileAccess: fileAccess)
                let file = root.appending(path: "other.md", directoryHint: .notDirectory)
                let changed = Data(Self.acmeWithOtherBody.utf8)
                fileAccess.run(onWrite: 1, at: file) { try? changed.write(to: file) }

                await #expect(throws: NoteMetadataEditError.conflict) {
                    try await fixture.session.setTags(try tags("work"), of: try NotePath("other.md"))
                }

                expectSameBytes(try readNoteFile("other.md", in: root), Self.acmeWithOtherBody)
            }
        }

        @Test func aFinderCopyOfTheOpenNoteIsTaggedAndTheOpenNotesFileIsUnchanged() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                try writeNoteFile("acme copy.md", Self.acme, in: root, modified: Self.past)

                try await fixture.session.setTags(try tags("work"), of: try NotePath("acme copy.md"))

                #expect(try readNoteFile("acme copy.md", in: root).contains("work"))
                expectSameBytes(try readNoteFile("acme.md", in: root), Self.acme)
                #expect(fixture.session.content == .note(text: "# Acme\n", isDirty: false))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailingSaveOfTheDirtyOpenNoteDoesNotStopTaggingAnotherNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("other.md", "# Other\n", in: root, modified: Self.past)
                let fixture = try await openNote("sub/acme.md", Self.acme, in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                let folder = root.appending(path: "sub")
                try makeReadOnly(folder)
                defer { restorePermissions(folder) }

                try await fixture.session.setTags(try tags("work"), of: try NotePath("other.md"))

                #expect(try readNoteFile("other.md", in: root).contains("work"))
                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: true))
            }
        }
    }

    @MainActor
    @Suite(.serialized)
    struct EditorSessionTagConcurrencyTests {
        @Test func anEditMadeWhileTheTagWriteIsHeldStaysDirtyAndIsSavedAfterwardsWithTheTags() async throws {
            try await withTemporaryRoot { root in
                let text = "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
                try writeNoteFile("acme.md", text, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                try await fixture.session.open(try NotePath("acme.md"))
                gate.holdNext(.writing)
                let work = try EMinorCore.Tag("work")

                let tagging = Task { try await fixture.session.setTags([work], of: try NotePath("acme.md")) }
                await gate.waitUntilHeld()
                fixture.session.edit("# Acme\ntyped\n", revision: fixture.session.reloadRevision)
                gate.release()
                try await tagging.value

                #expect(fixture.session.content == .note(text: "# Acme\ntyped\n", isDirty: true))
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()

                let bytes = try readNoteFile("acme.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("# Acme\ntyped\n"))
                #expect(fixture.session.content == .note(text: "# Acme\ntyped\n", isDirty: false))
            }
        }
    }
#endif
