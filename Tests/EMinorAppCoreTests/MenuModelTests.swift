#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct MenuModelTests {
        private static let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

        private func settings(_ json: String) throws -> UserSettings {
            UserSettings(file: try ConfigFile(parsing: Data(json.utf8)), homeDirectory: Self.home)
        }

        private func writeNotes(_ count: Int, in root: URL) throws {
            for number in 1...count {
                try writeNoteFile(
                    "note\(number).md",
                    "# Note \(number)\n",
                    in: root,
                    modified: Date(timeIntervalSince1970: Double(1_000 * number))
                )
            }
        }

        private func paths(_ model: MenuModel) -> [String] {
            model.recentNotes.map(\.path.description)
        }

        // MARK: Recent notes

        @Test func recentNotesAreTheFiveNewestByUpdated() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(7, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                let expected = ["note7.md", "note6.md", "note5.md", "note4.md", "note3.md"]
                #expect(paths(model).filter { expected.contains($0) } == expected)
                #expect(model.recentNotes.count == 5)
            }
        }

        @Test func fewerThanFiveNotesAreAllListed() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(2, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(paths(model).contains("note1.md"))
                #expect(paths(model).contains("note2.md"))
            }
        }

        @Test func pinnedNotesAreListedNewestFirstAndRecentNotesSkipThem() async throws {
            try await withTemporaryRoot { root in
                for number in 1...8 {
                    let text =
                        number == 1 || number == 3 ? "---\npinned: true\n---\n# Note \(number)\n" : "# Note \(number)\n"
                    try writeNoteFile(
                        "note\(number).md",
                        text,
                        in: root,
                        modified: Date(timeIntervalSince1970: Double(1_000 * number))
                    )
                }
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.pinnedNotes.map(\.path.description) == ["note3.md", "note1.md"])
                #expect(
                    model.recentNotes.map(\.path.description)
                        == ["note8.md", "note7.md", "note6.md", "note5.md", "note4.md"]
                )
            }
        }

        @Test func pinnedNotesAreCappedAtTen() async throws {
            try await withTemporaryRoot { root in
                for number in 1...12 {
                    try writeNoteFile(
                        "note\(number).md",
                        "---\npinned: true\n---\n# Note \(number)\n",
                        in: root,
                        modified: Date(timeIntervalSince1970: Double(1_000 * number))
                    )
                }
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.pinnedNotes.count == 10)
                #expect(model.pinnedNotes.first?.path.description == "note12.md")
                #expect(model.recentNotes.isEmpty)
            }
        }

        @Test func nothingPinnedLeavesThePinnedListEmpty() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(3, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.pinnedNotes.isEmpty)
                #expect(model.recentNotes.count == 3)
            }
        }

        @Test func noNotesFolderLeavesTheListEmpty() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let model = MenuModel(session: session)
            await model.refresh()
            #expect(model.recentNotes.isEmpty)
            #expect(model.pinnedNotes.isEmpty)
        }

        @Test func pinningMovesANoteBetweenTheLists() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(2, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.pinnedNotes.isEmpty)

                try await fixture.session.setPinned(true, of: try NotePath("note1.md"))
                await model.refresh()

                #expect(model.pinnedNotes.map(\.path.description) == ["note1.md"])
                #expect(!paths(model).contains("note1.md"))
            }
        }

        @Test func theListFollowsSavesCreatesAndTrashes() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(1, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                var revision = model.indexRevision
                await model.refresh()
                #expect(!paths(model).contains("fresh.md"))

                try await fixture.session.open(try NotePath("note1.md"))
                try await fixture.session.newNote()
                fixture.session.edit("# Fresh\nbody\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())
                #expect(model.indexRevision != revision)
                await model.refresh()
                #expect(paths(model).contains("fresh.md"))
                revision = model.indexRevision

                #expect(await fixture.session.trashCurrent())
                #expect(model.indexRevision != revision)
                await model.refresh()
                #expect(!paths(model).contains("fresh.md"))
            }
        }

        @Test func aSaveMovesTheNoteToTheTop() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(3, in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)

                try await fixture.session.open(try NotePath("note1.md"))
                fixture.session.edit("# Note 1\nedited\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())
                await model.refresh()
                #expect(paths(model).first == "note1.md")
            }
        }

        // MARK: Warnings

        private func writeConflictNote(_ name: String, in root: URL) throws {
            try writeNoteFile(
                name,
                "---\nconflict-of: 0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b\n---\n# Copy\n",
                in: root,
                modified: Date(timeIntervalSince1970: 1_000)
            )
        }

        @Test func conflictNotesBecomeAWarningWithTheirCount() async throws {
            try await withTemporaryRoot { root in
                try writeNotes(1, in: root)
                try writeConflictNote("a (conflict).md", in: root)
                try writeConflictNote("b (conflict).md", in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.warnings == [.conflictNotes(count: 2)])
            }
        }

        @Test func theConflictWarningDisappearsWithTheLastConflictNote() async throws {
            try await withTemporaryRoot { root in
                try writeConflictNote("a (conflict).md", in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                #expect(model.warnings == [.conflictNotes(count: 1)])

                try FileManager.default.removeItem(at: root.appending(path: "a (conflict).md"))
                try await fixture.store.scan()
                await model.refresh()
                #expect(model.warnings.isEmpty)
            }
        }

        @Test func noStoreMeansNoConflictWarning() async throws {
            try await withTemporaryRoot { root in
                try writeConflictNote("a (conflict).md", in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.refresh()
                model.setNotesStore(nil)
                await model.refresh()
                #expect(model.warnings.isEmpty)
            }
        }

        @Test func theConflictWarningComesAfterTheOtherWarnings() async throws {
            try await withTemporaryRoot { root in
                try writeConflictNote("a (conflict).md", in: root)
                let fixture = await SessionFixture(root: root)
                let model = MenuModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                model.setSettings(try settings("{}"), isUsable: false)
                await model.refresh()
                model.setControlServerError(.socketInUse)
                #expect(model.warnings == [.configInvalid, .controlServer(.socketInUse), .conflictNotes(count: 1)])
            }
        }

        @Test func settingsWithoutProblemsHaveNoWarnings() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setSettings(try settings("{\"hotkey\": \"ctrl+opt+n\"}"), isUsable: true)
            #expect(model.warnings.isEmpty)
            #expect(model.hotkey == Shortcut(parsing: "ctrl+opt+n"))
        }

        @Test func settingsWarningsBecomeWarnings() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setSettings(try settings("{\"fontSize\": \"big\", \"version\": \"x\"}"), isUsable: true)
            #expect(model.warnings.contains(.settings(.invalidValue(.fontSize))))
            #expect(model.warnings.contains(.settings(.invalidVersion)))
        }

        @Test func anUnusableConfigIsAWarningAndKeepsTheHotkey() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setSettings(try settings("{\"hotkey\": \"cmd+opt+k\", \"fontSize\": 1}"), isUsable: false)
            #expect(model.warnings == [.configInvalid])
            #expect(model.hotkey == Shortcut(parsing: "cmd+opt+k"))
        }

        @Test func aUsableConfigAfterAnUnusableOneClearsTheWarning() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setSettings(try settings("{}"), isUsable: false)
            model.setSettings(try settings("{}"), isUsable: true)
            #expect(model.warnings.isEmpty)
        }

        @Test func hotKeyProblemsNameTheShortcut() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            let shortcut = try #require(Shortcut(parsing: "opt+n"))
            model.setSettings(try settings("{\"hotkey\": \"opt+n\"}"), isUsable: true)

            model.setHotKeyProblem(.optionOnly)
            #expect(model.warnings == [.hotkeyOptionOnly(shortcut)])
            model.setHotKeyProblem(.unavailable)
            #expect(model.warnings == [.hotkeyUnavailable(shortcut)])
            model.setHotKeyProblem(nil)
            #expect(model.warnings.isEmpty)
        }

        @Test func aHotKeyProblemWithoutAShortcutShowsNothing() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setSettings(try settings("{\"hotkey\": \"\"}"), isUsable: false)
            model.setHotKeyProblem(.unavailable)
            #expect(model.warnings == [.configInvalid])
        }

        @Test func aControlServerErrorBecomesAWarning() {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            model.setControlServerError(.socketInUse)
            #expect(model.warnings == [.controlServer(.socketInUse)])
            model.setControlServerError(nil)
            #expect(model.warnings.isEmpty)
        }

        @Test func warningsAreOrderedConfigSettingsHotKeyControl() throws {
            let model = MenuModel(session: EditorSession(clock: ManualClock(), uiState: InMemoryUIState()))
            let shortcut = try #require(Shortcut(parsing: "opt+n"))
            model.setSettings(try settings("{\"hotkey\": \"opt+n\", \"fontSize\": 1}"), isUsable: true)
            model.setHotKeyProblem(.optionOnly)
            model.setControlServerError(.pathOccupied)
            #expect(
                model.warnings == [
                    .settings(.invalidValue(.fontSize)),
                    .hotkeyOptionOnly(shortcut),
                    .controlServer(.pathOccupied),
                ]
            )
        }
    }
#endif
