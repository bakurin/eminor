#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct EditorSessionConcurrencyTests {
        private func openFirstNote(in root: URL, gate: GatedFileAccess) async throws -> SessionFixture {
            try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
            try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
            let fixture = await SessionFixture(root: root, fileAccess: gate)
            try await fixture.session.open(try NotePath("a.md"))
            return fixture
        }

        @Test func editsTypedWhileASaveIsHeldAreSavedByTheNextSave() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = try await openFirstNote(in: root, gate: gate)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("# A\none", revision: revision)
                gate.holdNext(.writing)

                let first = Task { await fixture.session.saveNow() }
                await gate.waitUntilHeld()
                fixture.session.edit("# A\none two", revision: revision)
                gate.release()
                _ = await first.value

                #expect(fixture.session.content == .note(text: "# A\none two", isDirty: false))
                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\none two"))
            }
        }

        @Test func editsTypedWhileTheLeaveSaveIsHeldAreWrittenToTheFirstNoteBeforeTheSecondOpens() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = try await openFirstNote(in: root, gate: gate)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("# A\none", revision: revision)
                gate.holdNext(.writing)

                let leaving = Task { try await fixture.session.open(try NotePath("b.md")) }
                await gate.waitUntilHeld()
                fixture.session.edit("# A\none two", revision: revision)
                gate.release()
                try await leaving.value

                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\none two"))
                #expect(fixture.session.content == .note(text: "# B\n", isDirty: false))
            }
        }

        @Test func anEditWithAStaleRevisionNeverChangesTheNewlyOpenedNote() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = try await openFirstNote(in: root, gate: gate)
                let staleRevision = fixture.session.reloadRevision

                try await fixture.session.open(try NotePath("b.md"))
                fixture.session.edit("# A\nlate keystroke", revision: staleRevision)

                #expect(fixture.session.content == .note(text: "# B\n", isDirty: false))
                #expect(try readNoteFile("b.md", in: root) == "# B\n")
            }
        }

        @Test func saveNowDuringAHeldSaveRunsAfterIt() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = try await openFirstNote(in: root, gate: gate)
                let revision = fixture.session.reloadRevision
                fixture.session.edit("# A\none", revision: revision)
                gate.holdNext(.writing)

                let first = Task { await fixture.session.saveNow() }
                await gate.waitUntilHeld()
                fixture.session.edit("# A\ntwo", revision: revision)
                let second = Task { await fixture.session.saveNow() }
                gate.release()
                let results = await [first.value, second.value]

                #expect(results == [true, true])
                #expect(try readNoteFile("a.md", in: root).hasSuffix("# A\ntwo"))
                #expect(fixture.session.content == .note(text: "# A\ntwo", isDirty: false))
            }
        }
    }
#endif
