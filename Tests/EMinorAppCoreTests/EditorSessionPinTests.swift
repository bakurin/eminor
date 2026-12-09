#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionPinTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let acme =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"
        private static let pinned =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\npinned: true\n---\n# Acme\n"
        private static let broken = "---\nid: nope\n---\n# Broken\n"

        private func openNote(_ name: String, _ text: String, in root: URL) async throws -> SessionFixture {
            try writeNoteFile(name, text, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath(name))
            return fixture
        }

        @Test func pinningTheOpenNoteWritesItTogetherWithItsUnsavedText() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setPinned(true, of: try NotePath("acme.md"))

                let bytes = try readNoteFile("acme.md", in: root)
                #expect(bytes.contains("pinned: true\n"))
                #expect(bytes.hasSuffix("# Acme\nunsaved\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nunsaved\n", isDirty: false))
                #expect(fixture.session.isCurrentPinned)
                #expect(fixture.session.indexRevision > indexRevision)
                let summary = try #require(await fixture.store.summary(at: try NotePath("acme.md")))
                #expect(summary.isPinned)
            }
        }

        @Test func unpinningTheOpenNoteRemovesTheKey() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.pinned, in: root)
                #expect(fixture.session.isCurrentPinned)

                try await fixture.session.setPinned(false, of: try NotePath("acme.md"))

                #expect(!(try readNoteFile("acme.md", in: root)).contains("pinned"))
                #expect(!fixture.session.isCurrentPinned)
            }
        }

        @Test func pinningAnotherNoteWritesOnlyThatFileAndTheIndexFollows() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("other.md", Self.acme, in: root, modified: Self.past)
                let fixture = try await openNote("open.md", "# Open\n", in: root)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setPinned(true, of: try NotePath("other.md"))

                #expect(try readNoteFile("other.md", in: root).contains("pinned: true\n"))
                expectSameBytes(try readNoteFile("open.md", in: root), "# Open\n")
                #expect(!fixture.session.isCurrentPinned)
                #expect(fixture.session.indexRevision > indexRevision)
                let summary = try #require(await fixture.store.summary(at: try NotePath("other.md")))
                #expect(summary.isPinned)
            }
        }

        @Test func aNoteInTheRequestedStateIsNotWritten() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.pinned, in: root)
                let indexRevision = fixture.session.indexRevision

                try await fixture.session.setPinned(true, of: try NotePath("acme.md"))

                expectSameBytes(try readNoteFile("acme.md", in: root), Self.pinned)
                #expect(fixture.session.indexRevision == indexRevision)
            }
        }

        @Test func aNoteThatIsNotDownloadedIsNotPinned() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let availability = FakeContentAvailability()
                availability.setLocal(false, at: file)
                let fixture = await SessionFixture(root: root, contentAvailability: availability)

                await #expect(throws: NoteMetadataEditError.notDownloaded) {
                    try await fixture.session.setPinned(true, of: try NotePath("acme.md"))
                }

                expectSameBytes(try readNoteFile("acme.md", in: root), Self.acme)
            }
        }

        @Test func invalidFrontmatterIsNotPinned() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("broken.md", Self.broken, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)

                await #expect(throws: NoteMetadataEditError.frontmatterInvalid) {
                    try await fixture.session.setPinned(true, of: try NotePath("broken.md"))
                }

                expectSameBytes(try readNoteFile("broken.md", in: root), Self.broken)
            }
        }

        @Test func aMissingFileCannotBePinned() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                await #expect(throws: NoteMetadataEditError.notFound) {
                    try await fixture.session.setPinned(true, of: try NotePath("missing.md"))
                }
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedWriteIsReportedAndLeavesTheFileUnchanged() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/acme.md", Self.acme, in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                let folder = root.appending(path: "sub")
                try makeReadOnly(folder)
                defer { restorePermissions(folder) }

                await #expect(throws: NoteMetadataEditError.couldNotSave) {
                    try await fixture.session.setPinned(true, of: try NotePath("sub/acme.md"))
                }

                expectSameBytes(try readNoteFile("sub/acme.md", in: root), Self.acme)
            }
        }

        @Test func canPinCurrentFollowsTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                #expect(!fixture.session.canPinCurrent)

                try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                try await fixture.session.open(try NotePath("acme.md"))
                #expect(fixture.session.canPinCurrent)
            }
        }

        @Test func canPinCurrentIsFalseWithoutAFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                fixture.session.edit("Draft", revision: fixture.session.reloadRevision)

                #expect(!fixture.session.canPinCurrent)
                #expect(!fixture.session.isCurrentPinned)
            }
        }

        @Test func canPinCurrentIsFalseForANoteDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("acme.md", Self.acme, in: root)
                try FileManager.default.removeItem(at: root.appending(component: "acme.md"))
                await fixture.session.panelDidShow()

                #expect(!fixture.session.canPinCurrent)
            }
        }

        @Test func canPinCurrentIsFalseForInvalidFrontmatter() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openNote("broken.md", Self.broken, in: root)

                #expect(!fixture.session.canPinCurrent)
            }
        }

        @Test func canPinCurrentIsFalseForANoteThatIsNotDownloaded() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
                let availability = FakeContentAvailability()
                availability.setLocal(false, at: file)
                let fixture = await SessionFixture(root: root, contentAvailability: availability)
                try await fixture.session.open(try NotePath("acme.md"))

                #expect(fixture.session.content == .downloading(try NotePath("acme.md")))
                #expect(!fixture.session.canPinCurrent)
            }
        }
    }
#endif
