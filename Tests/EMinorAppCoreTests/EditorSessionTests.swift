#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorSessionTests {
        private static let noteText =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\nbody\n"

        private func path(_ name: String) throws -> NotePath {
            try NotePath(name)
        }

        @Test func contentIsLoadingUntilTheFirstFolderIsSet() {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            #expect(session.content == .loading)
        }

        @Test func noFolderShowsThePlaceholder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            #expect(session.content == .noFolder)
        }

        @Test func openingShowsTheBodyWithoutFrontmatterAndSavingRestoresIt() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try path("acme.md"))
                #expect(fixture.session.content == .note(text: "# Acme\nbody\n", isDirty: false))

                fixture.session.edit("# Acme\nbody\nmore\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                let saved = try readNoteFile("acme.md", in: root)
                #expect(
                    saved.hasPrefix("---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n")
                )
                #expect(saved.hasSuffix("---\n# Acme\nbody\nmore\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nbody\nmore\n", isDirty: false))
            }
        }

        @Test func anEditSavesAfterHalfASecondAndNotBefore() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))

                fixture.session.edit("# Acme\nchanged\n", revision: fixture.session.reloadRevision)
                fixture.clock.advance(by: .milliseconds(499))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root) == Self.noteText)
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: true))

                fixture.clock.advance(by: .milliseconds(1))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\nchanged\n"))
                #expect(fixture.session.content == .note(text: "# Acme\nchanged\n", isDirty: false))
            }
        }

        @Test func aSecondEditRestartsTheWait() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))
                let revision = fixture.session.reloadRevision

                fixture.session.edit("# Acme\none\n", revision: revision)
                fixture.clock.advance(by: .milliseconds(400))
                fixture.session.edit("# Acme\ntwo\n", revision: revision)
                fixture.clock.advance(by: .milliseconds(400))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root) == Self.noteText)

                fixture.clock.advance(by: .milliseconds(100))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\ntwo\n"))
            }
        }

        @Test func saveNowSavesAtOnceAndCancelsThePendingAutosave() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try path("acme.md"))

                fixture.session.edit("# Acme\nnow\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())
                #expect(try readNoteFile("acme.md", in: root).hasSuffix("---\n# Acme\nnow\n"))

                let revisionBefore = fixture.session.indexRevision
                fixture.clock.advance(by: .seconds(1))
                await fixture.session.waitUntilIdle()
                #expect(fixture.session.indexRevision == revisionBefore)
            }
        }

        @Test func aNewNoteWritesNothingWhileItsFirstLineIsTyped() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision

                fixture.session.edit("Shopping", revision: revision)
                fixture.clock.advance(by: .seconds(5))
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries.isEmpty)
            }
        }

        @Test func aLineBreakAfterTheFirstLineCreatesOneFileNamedAfterIt() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let revision = fixture.session.reloadRevision

                fixture.session.edit("Shopping list\n", revision: revision)
                await fixture.session.waitUntilIdle()
                fixture.session.edit("Shopping list\nmilk", revision: revision)
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries == ["shopping-list.md"])
                #expect(fixture.session.content == .note(text: "Shopping list\nmilk", isDirty: true))
                fixture.clock.advance(by: .milliseconds(500))
                await fixture.session.waitUntilIdle()
                #expect(try readNoteFile("shopping-list.md", in: root).hasSuffix("---\n\nShopping list\nmilk"))
            }
        }

        @Test func aLeadingLineBreakAloneCreatesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                fixture.session.edit("\n", revision: fixture.session.reloadRevision)
                await fixture.session.waitUntilIdle()

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries.isEmpty)
            }
        }

        @Test func saveNowCreatesANewNoteWithoutALineBreak() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)

                fixture.session.edit("Quick thought", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
                #expect(entries == ["quick-thought.md"])
            }
        }

        @Test func onReloadTellsWhetherTheTextIsANewVersionOfTheNoteAlreadyShown() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                var keeps: [Bool] = []
                fixture.session.onReload = { _, _, keepsSelection in keeps.append(keepsSelection) }

                try await fixture.session.open(try path("a.md"))
                try await fixture.session.open(try path("b.md"))
                try writeNoteFile("b.md", "# B\nmore\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                await fixture.session.panelDidShow()

                #expect(keeps == [false, false, true])
            }
        }

        @Test func editsNeverChangeTheReloadRevisionButOpenAndSwitchDoAndCallOnReloadOnce() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let fixture = await SessionFixture(root: root)
                var reloads: [(String, Int)] = []
                fixture.session.onReload = { text, revision, _ in reloads.append((text, revision)) }

                try await fixture.session.open(try path("a.md"))
                let revision = fixture.session.reloadRevision
                #expect(reloads.count == 1)
                #expect(reloads.first?.0 == "# A\n")
                #expect(reloads.first?.1 == revision)

                fixture.session.edit("# A\nx", revision: revision)
                fixture.session.edit("# A\nxy", revision: revision)
                #expect(fixture.session.reloadRevision == revision)
                #expect(reloads.count == 1)

                try await fixture.session.open(try path("b.md"))
                #expect(fixture.session.reloadRevision == revision + 1)
                #expect(reloads.count == 2)
                #expect(reloads.last?.0 == "# B\n")
            }
        }

        @Test func aNoteOverTheSizeLimitShowsThePlaceholder() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("big.md", String(repeating: "x", count: 200), in: root)
                let clock = ManualClock()
                let session = EditorSession(clock: clock, uiState: InMemoryUIState(), maximumNoteSize: 100)
                await session.setNotesFolder(makeStore(root: root), folderKey: "notes")

                try await session.open(try path("big.md"))

                #expect(session.content == .tooLarge(try path("big.md")))
            }
        }

        @Test func aNoteThatIsNotUTF8IsUnreadable() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", Data([0xFF, 0xFE, 0x41]), in: root)
                let fixture = await SessionFixture(root: root)

                try await fixture.session.open(try path("bad.md"))

                #expect(fixture.session.content == .unreadable(try path("bad.md")))
            }
        }
    }
#endif
