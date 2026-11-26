#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionLinkTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let composedName = "caf\u{E9}.md"
        private static let decomposedName = "cafe\u{301}.md"

        private func markdownFiles(in root: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".md") }.sorted()
        }

        private func openFixture(_ name: String, in root: URL, extra: [String] = []) async throws -> SessionFixture {
            try writeNoteFile(name, "# \(name)\n", in: root, modified: Self.past)
            for other in extra {
                try writeNoteFile(other, "# \(other)\n", in: root, modified: Self.past)
            }
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath(name))
            return fixture
        }

        // Creates the file with the exact bytes of its name; Foundation would store the name decomposed
        private func createFile(named name: String, in root: URL) throws {
            let descriptor = open(root.path + "/" + name, O_WRONLY | O_CREAT | O_EXCL, 0o644)
            guard descriptor >= 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let bytes = Array("# Cafe\n".utf8)
            let written = write(descriptor, bytes, bytes.count)
            close(descriptor)
            guard written == bytes.count else {
                throw POSIXError(.EIO)
            }
        }

        private func makeReadOnly(_ root: URL) throws {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        }

        private func restorePermissions(_ root: URL) {
            // Cleanup of the temporary root needs write access again; a failure here only leaves a temp folder
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        }

        @Test func aLinkToAnExistingNoteSavesTheCurrentEditsAndOpensIt() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root, extra: ["b.md"])
                fixture.session.edit("# A\nedited\n", revision: fixture.session.reloadRevision)

                #expect(await fixture.session.openLink("b.md") == .opened)

                #expect(fixture.session.content == .note(text: "# b.md\n", isDirty: false))
                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\nedited\n"))
            }
        }

        @Test func aLinkToTheOpenNoteReloadsNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root)
                fixture.session.edit("# A\nedited\n", revision: fixture.session.reloadRevision)
                let revision = fixture.session.reloadRevision

                #expect(await fixture.session.openLink("a.md") == .opened)

                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.content == .note(text: "# A\nedited\n", isDirty: true))
            }
        }

        @Test func aLinkSpelledInAnotherNormalizationFormIsTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                try createFile(named: Self.composedName, in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath(Self.composedName))
                fixture.session.edit("# Cafe\nedited\n", revision: fixture.session.reloadRevision)
                let revision = fixture.session.reloadRevision

                #expect(await fixture.session.openLink(Self.decomposedName) == .opened)

                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.content == .note(text: "# Cafe\nedited\n", isDirty: true))
                #expect(fixture.session.banner == nil)
                #expect(try markdownFiles(in: root).count == 1)
            }
        }

        @Test(.enabled(if: !isTemporaryVolumeCaseSensitive))
        func aLinkInAnotherCaseIsTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("acme.md", in: root)
                fixture.session.edit("# Acme\nedited\n", revision: fixture.session.reloadRevision)
                let revision = fixture.session.reloadRevision

                #expect(await fixture.session.openLink("ACME.md") == .opened)

                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.content == .note(text: "# Acme\nedited\n", isDirty: true))
                #expect(fixture.session.banner == nil)
                #expect(try markdownFiles(in: root) == ["acme.md"])
            }
        }

        @Test(.enabled(if: !isTemporaryVolumeCaseSensitive))
        func aLinkInAnotherCaseOpensTheNoteSpelledAsOnDisk() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root, extra: ["acme.md"])

                #expect(await fixture.session.openLink("ACME.md") == .opened)

                #expect(fixture.session.content == .note(text: "# acme.md\n", isDirty: false))
                let stored = try #require(fixture.uiState.lastNote(forFolder: SessionFixture.folderKey))
                #expect(stored.contains("acme.md"))
                #expect(!stored.contains("ACME"))
            }
        }

        @Test func aLinkSpelledInAnotherNormalizationFormOpensTheNoteSpelledAsOnDisk() async throws {
            try await withTemporaryRoot { root in
                try createFile(named: Self.composedName, in: root)
                let fixture = try await openFixture("a.md", in: root)

                #expect(await fixture.session.openLink(Self.decomposedName) == .opened)

                #expect(fixture.session.content == .note(text: "# Cafe\n", isDirty: false))
                let stored = try #require(fixture.uiState.lastNote(forFolder: SessionFixture.folderKey))
                expectSameBytes(stored, "path:" + Self.composedName)
            }
        }

        @Test func aLinkToAMissingNoteIsUnavailableAndLeavesTheSessionAlone() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root)
                let revision = fixture.session.reloadRevision
                let index = fixture.session.indexRevision

                #expect(await fixture.session.openLink("missing.md") == .unavailable)

                #expect(fixture.session.content == .note(text: "# a.md\n", isDirty: false))
                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.indexRevision == index)
                #expect(fixture.session.banner == nil)
            }
        }

        @Test func relativeLinksResolveAgainstTheFolderOfTheOpenNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# sub/a\n", in: root, modified: Self.past)
                try writeNoteFile("sub/b.md", "# sub/b\n", in: root, modified: Self.past)
                try writeNoteFile("b.md", "# root b\n", in: root, modified: Self.past)
                try writeNoteFile("root.md", "# root\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("sub/a.md"))

                #expect(await fixture.session.openLink("b.md") == .opened)
                #expect(fixture.session.content == .note(text: "# sub/b\n", isDirty: false))

                #expect(await fixture.session.openLink("../root.md") == .opened)
                #expect(fixture.session.content == .note(text: "# root\n", isDirty: false))

                try await fixture.session.open(try NotePath("sub/a.md"))
                #expect(await fixture.session.openLink("/b.md") == .opened)
                #expect(fixture.session.content == .note(text: "# root b\n", isDirty: false))
            }
        }

        @Test func aNewUnsavedNoteResolvesLinksAgainstTheRoot() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/b.md", "# sub/b\n", in: root, modified: Self.past)
                try writeNoteFile("b.md", "# root b\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.newNote()

                #expect(await fixture.session.openLink("b.md") == .opened)

                #expect(fixture.session.content == .note(text: "# root b\n", isDirty: false))
            }
        }

        @Test func ignoredAndExternalDestinationsLeaveADirtyNoteUntouched() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root)
                fixture.session.edit("# A\nedited\n", revision: fixture.session.reloadRevision)
                let before = try readNoteFile("a.md", in: root)

                #expect(await fixture.session.openLink("smb://host/share") == .ignored)
                #expect(await fixture.session.openLink("file:///etc/hosts") == .ignored)

                #expect(fixture.session.content == .note(text: "# A\nedited\n", isDirty: true))
                #expect(try readNoteFile("a.md", in: root) == before)
            }
        }

        @Test func ignoredAndExternalDestinationsLeaveTheSessionUntouched() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root)
                let revision = fixture.session.reloadRevision
                let index = fixture.session.indexRevision

                #expect(await fixture.session.openLink("#section") == .ignored)
                #expect(await fixture.session.openLink("image.png") == .ignored)
                let url = try #require(URL(string: "https://example.com/page"))
                #expect(await fixture.session.openLink("https://example.com/page") == .external(url))

                #expect(fixture.session.content == .note(text: "# a.md\n", isDirty: false))
                #expect(fixture.session.reloadRevision == revision)
                #expect(fixture.session.indexRevision == index)
            }
        }

        @Test func aNoteLinkWithoutANotesFolderIsUnavailable() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())

            #expect(await session.openLink("b.md") == .unavailable)
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveIsUnavailableAndShowsTheBanner() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openFixture("a.md", in: root, extra: ["b.md"])
                defer { restorePermissions(root) }
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appending(path: "a.md"))
                try makeReadOnly(root)

                #expect(await fixture.session.openLink("b.md") == .unavailable)

                #expect(fixture.session.banner == .leaveRefused)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
            }
        }
    }
#endif
