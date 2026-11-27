#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionSavedHookTests {
        private static let past = Date(timeIntervalSince1970: 1_000)

        @MainActor
        private final class SaveCounter {
            var count = 0
        }

        private func counting(_ session: EditorSession) -> SaveCounter {
            let counter = SaveCounter()
            session.onNoteSaved = { counter.count += 1 }
            return counter
        }

        @Test func anAutosaveCallsTheHookOnce() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let counter = counting(fixture.session)

                fixture.session.edit("# A\nchanged\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(499))
                await fixture.session.waitUntilIdle()
                #expect(counter.count == 0)

                fixture.clock.advance(by: .milliseconds(1))
                await fixture.session.waitUntilIdle()
                #expect(counter.count == 1)
            }
        }

        @Test func creatingTheFileOfANewNoteCallsTheHookOnce() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let counter = counting(fixture.session)

                fixture.session.edit("Shopping list\n", revision: fixture.session.reloadRevision)
                await fixture.session.waitUntilIdle()

                #expect(counter.count == 1)
            }
        }

        @Test func saveNowCallsTheHook() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let counter = counting(fixture.session)

                fixture.session.edit("Quick thought", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                #expect(counter.count == 1)
            }
        }

        @Test func leavingADirtyNoteForAnotherFolderCallsTheHook() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let counter = counting(fixture.session)
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)

                try await withTemporaryRoot { other in
                    let result = await fixture.session.setNotesFolder(makeStore(root: other), folderKey: "other")

                    #expect(result == .switched)
                    #expect(counter.count == 1)
                    let saved = try readNoteFile("a.md", in: root)
                    #expect(saved.hasSuffix("# A\nunsaved\n"))
                }
            }
        }

        @Test func savingABlankNewNoteDoesNotCallTheHook() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let counter = counting(fixture.session)

                fixture.session.edit("   ", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                #expect(counter.count == 0)
            }
        }

        @Test func aCleanNoteSavedAgainDoesNotCallTheHook() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let counter = counting(fixture.session)

                #expect(await fixture.session.saveNow())

                #expect(counter.count == 0)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedSaveDoesNotCallTheHook() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let counter = counting(fixture.session)
                fixture.session.edit("# A\nchanged\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                #expect(await fixture.session.saveNow() == false)

                #expect(counter.count == 0)
            }
        }

        @Test func aTagWriteOfAnotherNoteDoesNotCallTheHook() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Self.past)
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.openExisting(try NotePath("a.md"))
                let counter = counting(fixture.session)

                try await fixture.session.setTags([try EMinorCore.Tag("work")], of: try NotePath("b.md"))

                #expect(counter.count == 0)
            }
        }
    }
#endif
