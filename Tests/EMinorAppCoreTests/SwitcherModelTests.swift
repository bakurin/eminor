#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct SwitcherModelTests {
        private static func modified(_ seconds: Double) -> Date {
            Date(timeIntervalSince1970: seconds)
        }

        private func model(for fixture: SessionFixture) -> SwitcherModel {
            let model = SwitcherModel(session: fixture.session)
            model.setNotesStore(fixture.store)
            return model
        }

        private func paths(_ model: SwitcherModel) -> [String] {
            model.results.map(\.path.description)
        }

        private func writeThreeNotes(in root: URL) throws {
            try writeNoteFile("old.md", "# Old plan\n", in: root, modified: Self.modified(1_000))
            try writeNoteFile("mid.md", "# Meeting\n", in: root, modified: Self.modified(2_000))
            try writeNoteFile("new.md", "# Newest\n", in: root, modified: Self.modified(3_000))
        }

        // MARK: Hints

        @Test func hintsFollowTheResultsTheQueryAndTheTagField() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                #expect(model.hints == [.open, .editTags, .togglePin(isPinned: false), .moveToTrash, .close])

                model.setQuery("zzzz")
                #expect(model.results.isEmpty)
                #expect(model.hints == [.close, .create(title: "zzzz")])

                model.setQuery("")
                model.beginTagEdit()
                #expect(model.hints == [.save, .cancel])
            }
        }

        @Test func hintsOfferUnpinForAPinnedSelectedRow() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                #expect(await model.togglePinSelected())
                #expect(model.hints == [.open, .editTags, .togglePin(isPinned: true), .moveToTrash, .close])
                #expect(await model.togglePinSelected())
                #expect(model.hints == [.open, .editTags, .togglePin(isPinned: false), .moveToTrash, .close])
            }
        }

        @Test func hintsWithoutResultsOrQueryOnlyClose() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let model = SwitcherModel(session: session)

            #expect(model.hints == [.close])
        }

        // MARK: Presentation

        @Test func toggleOpensWithAnEmptyQueryAndResultsByUpdated() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.toggle()

                #expect(model.isPresented)
                #expect(model.query.isEmpty)
                let listed = paths(model).filter { ["new.md", "mid.md", "old.md"].contains($0) }
                #expect(listed == ["new.md", "mid.md", "old.md"])
                #expect(model.selectedPath == model.results.first?.path)
            }
        }

        @Test func toggleClosesAnOpenSwitcherAndReopensWithAnEmptyQuery() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("meet")

                await model.toggle()
                #expect(!model.isPresented)

                await model.toggle()
                #expect(model.isPresented)
                #expect(model.query.isEmpty)
                #expect(paths(model).contains("new.md"))
            }
        }

        @Test func toggleDoesNothingWithoutAFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let model = SwitcherModel(session: session)

            await model.toggle()

            #expect(!model.isPresented)
        }

        @Test func aNoteWrittenBehindTheStoresBackIsListedWhenToggleReturns() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))

                await model.toggle()

                #expect(paths(model).first == "cli.md")
            }
        }

        // MARK: Watched folder

        private func watchedFixture(
            root: URL,
            fileAccess: GatedFileAccess
        ) async -> (SessionFixture, AsyncStream<FolderChange>.Continuation) {
            let (stream, continuation) = AsyncStream.makeStream(of: FolderChange.self)
            let fixture = await SessionFixture(root: root, fileAccess: fileAccess, changes: stream)
            return (fixture, continuation)
        }

        @Test func aWatchedSwitcherListsANoteChangedWhileItWasClosed() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let (fixture, continuation) = await watchedFixture(root: root, fileAccess: GatedFileAccess())
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                let revision = fixture.session.indexRevision

                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))
                continuation.yield(.notes([try NotePath("cli.md")]))
                await waitUntil { fixture.session.indexRevision != revision }
                await model.toggle()

                #expect(paths(model).first == "cli.md")
            }
        }

        @Test func openingAWatchedSwitcherReadsNoFiles() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let access = GatedFileAccess()
                let (fixture, _) = await watchedFixture(root: root, fileAccess: access)
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                let reads = access.readCount

                await model.toggle()

                #expect(model.isPresented)
                #expect(access.readCount == reads)
            }
        }

        @Test func anUnwatchedFolderStillRescansWhenOpened() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let access = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: access)
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                let reads = access.readCount

                await model.toggle()

                #expect(access.readCount > reads)
            }
        }

        @Test func aFolderWhoseStreamEndedRescansAgain() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let (fixture, continuation) = await watchedFixture(root: root, fileAccess: GatedFileAccess())
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                continuation.finish()
                await waitUntil { !fixture.session.isWatching }
                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))

                await model.toggle()

                #expect(paths(model).first == "cli.md")
            }
        }

        @Test func aChangeAppliedWhileAWatchedSwitcherIsOpenUpdatesTheList() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let (fixture, continuation) = await watchedFixture(root: root, fileAccess: GatedFileAccess())
                let model = model(for: fixture)
                await model.toggle()
                let revision = fixture.session.indexRevision

                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))
                continuation.yield(.notes([try NotePath("cli.md")]))
                await waitUntil { fixture.session.indexRevision != revision }
                await model.sessionDidChange()

                #expect(paths(model).first == "cli.md")
            }
        }

        @Test func applyDropsAListOlderThanTheLastApplied() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                let before = model.results

                model.apply([], revision: fixture.session.indexRevision - 1)

                #expect(model.results == before)
            }
        }

        @Test func applyAcceptsAListWithTheLastAppliedRevision() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.apply([], revision: fixture.session.indexRevision)

                #expect(model.results.isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedRescanKeepsTheListAndTheSwitcherOpen() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                let before = paths(model)
                try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: root.path)
                defer { restorePermissions(root) }

                await model.toggle()

                #expect(model.isPresented)
                #expect(paths(model) == before)
            }
        }

        // MARK: Query and selection

        @Test func typingNarrowsTheResultsAndSelectsTheFirst() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.moveSelection(by: 1)

                model.setQuery("mtng")

                #expect(paths(model) == ["mid.md"])
                #expect(model.selectedPath == model.results.first?.path)
            }
        }

        @Test func openSelectedRightAfterSetQueryOpensTheFirstResultOfThatQuery() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.setQuery("meeting")
                let didOpen = await model.openSelected()

                #expect(didOpen)
                #expect(fixture.session.content == .note(text: "# Meeting\n", isDirty: false))
            }
        }

        @Test func selectionClampsAtBothEnds() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                let first = try #require(model.results.first?.path)
                let last = try #require(model.results.last?.path)

                model.moveSelection(by: -1)
                #expect(model.selectedPath == first)
                model.moveSelection(by: 100)
                #expect(model.selectedPath == last)
                model.moveSelection(by: 1)
                #expect(model.selectedPath == last)
            }
        }

        @Test func selectionSurvivesARefreshWhileItsNoteIsListed() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))
                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))
                await fixture.session.rescanIndex()

                await model.refresh()

                #expect(model.selectedPath == (try NotePath("old.md")))
                #expect(paths(model).contains("cli.md"))
            }
        }

        @Test func selectIgnoresAPathThatIsNotListed() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                let selected = model.selectedPath

                model.select(try NotePath("missing.md"))

                #expect(model.selectedPath == selected)
            }
        }

        // MARK: Session changes

        @Test func sessionDidChangeClosesAfterAnotherNoteIsShown() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                try await fixture.session.open(try NotePath("old.md"))
                await model.sessionDidChange()

                #expect(!model.isPresented)
            }
        }

        @Test func sessionDidChangeRefreshesAfterAnIndexChangeAndStaysOpen() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))
                await fixture.session.rescanIndex()
                #expect(!paths(model).contains("cli.md"))

                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(paths(model).contains("cli.md"))
            }
        }

        @Test func sessionDidChangeWithoutAChangeLeavesTheSwitcherAsItIs() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                let before = model.results

                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(model.results == before)
            }
        }

        @Test func sessionDidChangeDoesNothingWhileClosed() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.dismiss()
                let before = model.results
                try writeNoteFile("cli.md", "# From the CLI\n", in: root, modified: Self.modified(4_000))
                await fixture.session.rescanIndex()

                await model.sessionDidChange()

                #expect(model.results == before)
            }
        }

        @Test func dismissAndEscapeClose() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                #expect(!model.handleEscape())

                await model.toggle()
                #expect(model.handleEscape())
                #expect(!model.isPresented)

                await model.toggle()
                model.dismiss()
                #expect(!model.isPresented)
            }
        }

        // MARK: Open

        @Test func openSelectedOpensTheNoteAndCloses() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))

                let didOpen = await model.openSelected()

                #expect(didOpen)
                #expect(!model.isPresented)
                #expect(fixture.session.content == .note(text: "# Old plan\n", isDirty: false))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func openSelectedWithARefusedLeaveClosesAndShowsTheBanner() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# A\n", in: root, modified: Self.modified(1_000))
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.modified(2_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("sub/a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                let subfolder = root.appendingPathComponent("sub")
                try makeReadOnly(subfolder)
                defer { restorePermissions(subfolder) }
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("b.md"))

                let didOpen = await model.openSelected()

                #expect(didOpen)
                #expect(!model.isPresented)
                #expect(fixture.session.banner == .leaveRefused)
                #expect(fixture.session.content == .note(text: "# A\nunsaved\n", isDirty: true))
            }
        }

        @Test func openSelectedOnARowWhoseFileIsGoneStaysOpenAndDropsTheRow() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))
                try FileManager.default.removeItem(at: root.appendingPathComponent("old.md"))

                let didOpen = await model.openSelected()

                #expect(!didOpen)
                #expect(model.isPresented)
                #expect(!paths(model).contains("old.md"))
                #expect(model.selectedPath != (try NotePath("old.md")))
            }
        }

        @Test func openSelectedWithoutResultsReturnsFalse() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("zzzzzz")

                #expect(await model.openSelected() == false)
                #expect(model.isPresented)
            }
        }

        // MARK: Trash

        @Test func trashSelectedMovesTheNoteToTheTrashAndSelectsTheRowInItsPlace() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("mid.md"))

                let didTrash = await model.trashSelected()

                #expect(didTrash)
                #expect(model.isPresented)
                #expect(paths(model) == ["new.md", "old.md"])
                #expect(model.selectedPath == (try NotePath("old.md")))
                #expect(!noteFileExists("mid.md", in: root))
                #expect(noteFileExists(".trash/mid.md", in: root))
            }
        }

        @Test func trashSelectedOnTheLastRowSelectsTheRowAboveIt() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))

                #expect(await model.trashSelected())

                #expect(model.selectedPath == (try NotePath("mid.md")))
            }
        }

        @Test func trashSelectedLeavesAnotherOpenNoteShown() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("new.md"))
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))

                #expect(await model.trashSelected())
                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(fixture.session.content == .note(text: "# Newest\n", isDirty: false))
            }
        }

        @Test func trashSelectedOnTheOpenNoteSavesItShowsANewEmptyNoteAndStaysOpen() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("mid.md"))
                fixture.session.edit("# Meeting\nunsaved", revision: fixture.session.reloadRevision)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("mid.md"))

                #expect(await model.trashSelected())
                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(paths(model) == ["new.md", "old.md"])
                #expect(fixture.session.content == .note(text: "", isDirty: false))
                #expect(try readNoteFile(".trash/mid.md", in: root).hasSuffix("# Meeting\nunsaved"))
            }
        }

        @Test func trashSelectedOnARowWhoseFileIsGoneReturnsFalseAndDropsTheRow() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("mid.md"))
                try FileManager.default.removeItem(at: root.appendingPathComponent("mid.md"))

                let didTrash = await model.trashSelected()

                #expect(!didTrash)
                #expect(model.isPresented)
                #expect(paths(model) == ["new.md", "old.md"])
            }
        }

        @Test func trashSelectedDoesNothingWithoutAResultOrWithTheTagFieldOpen() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()
                #expect(!model.canTrashSelected)
                #expect(await model.trashSelected() == false)

                model.cancelTagField()
                model.setQuery("zzzzzz")
                #expect(!model.canTrashSelected)
                #expect(await model.trashSelected() == false)

                #expect(!noteFileExists(".trash", in: root))
                #expect(noteFileExists("new.md", in: root))
            }
        }

        // MARK: Edge cases

        @Test func anEmptyFolderListsNothingAndStillCreatesFromTheQuery() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.toggle()
                #expect(model.isPresented)
                #expect(model.results.isEmpty)
                #expect(model.selectedPath == nil)
                #expect(await model.openSelected() == false)
                #expect(model.isPresented)

                model.setQuery("First idea")
                #expect(await model.createFromQuery())
                #expect(fixture.session.content == .note(text: "# First idea\n", isDirty: false))
            }
        }

        @Test func aTooLargeNoteIsListedAndOpensAsItsPlaceholder() async throws {
            try await withTemporaryRoot { root in
                let large = "# Huge\n" + String(repeating: "x", count: 1_100_000) + "\n"
                try writeNoteFile("huge.md", large, in: root, modified: Self.modified(1_000))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("huge")
                #expect(paths(model) == ["huge.md"])

                #expect(await model.openSelected())

                #expect(!model.isPresented)
                #expect(fixture.session.content == .tooLarge(try NotePath("huge.md")))
            }
        }

        @Test func anUnreadableNoteIsListedByItsFilenameAndOpensAsAPlaceholder() async throws {
            try await withTemporaryRoot { root in
                try Data([0xFF, 0xFE, 0x00, 0xC3, 0x28]).write(to: root.appendingPathComponent("broken.md"))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("broken")
                #expect(paths(model) == ["broken.md"])

                #expect(await model.openSelected())

                #expect(fixture.session.content == .unreadable(try NotePath("broken.md")))
            }
        }

        @Test func notesSharingAnIDAreListedSeparatelyAndOpenByPath() async throws {
            try await withTemporaryRoot { root in
                let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
                let head = "---\nid: \(id)\n---\n# Twin\n"
                try writeNoteFile("one.md", head + "first\n", in: root, modified: Self.modified(1_000))
                try writeNoteFile("sub/two.md", head + "second\n", in: root, modified: Self.modified(2_000))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("twin")
                #expect(paths(model) == ["sub/two.md", "one.md"])
                model.select(try NotePath("one.md"))

                #expect(await model.openSelected())

                #expect(fixture.session.content == .note(text: "# Twin\nfirst\n", isDirty: false))
            }
        }

        @Test func aConflictNoteIsMarkedInTheResults() async throws {
            try await withTemporaryRoot { root in
                let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
                try writeNoteFile("plain.md", "# Plain\n", in: root, modified: Self.modified(1_000))
                try writeNoteFile(
                    "plain (conflict).md",
                    "---\nconflict-of: \(id)\n---\n# Plain\n",
                    in: root,
                    modified: Self.modified(2_000)
                )
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.toggle()

                let flags = Dictionary(
                    uniqueKeysWithValues: model.results.map { ($0.path.description, $0.isConflictNote) }
                )
                #expect(flags["plain (conflict).md"] == true)
                #expect(flags["plain.md"] == false)
            }
        }

        // MARK: Conflicts only

        private func writeConflictFixture(in root: URL) throws {
            let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
            try writeNoteFile("plain.md", "# Plain\n", in: root, modified: Self.modified(1_000))
            try writeNoteFile(
                "plain (conflict).md",
                "---\nconflict-of: \(id)\n---\n# Plain\n",
                in: root,
                modified: Self.modified(2_000)
            )
            try writeNoteFile(
                "other (conflict).md",
                "---\nconflict-of: \(id)\n---\n# Other\n",
                in: root,
                modified: Self.modified(3_000)
            )
        }

        @Test func showConflictsListsOnlyConflictNotesAndTheQueryFiltersWithinThem() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.showConflicts()

                #expect(model.isPresented)
                #expect(model.isConflictsOnly)
                #expect(paths(model) == ["other (conflict).md", "plain (conflict).md"])

                model.setQuery("plain")
                #expect(paths(model) == ["plain (conflict).md"])
            }
        }

        @Test func showConflictsListsPinnedConflictNotesFirst() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
                try writeNoteFile(
                    "old (conflict).md",
                    "---\nconflict-of: \(id)\npinned: true\n---\n# Old\n",
                    in: root,
                    modified: Self.modified(500)
                )
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.showConflicts()

                #expect(paths(model) == ["old (conflict).md", "other (conflict).md", "plain (conflict).md"])
            }
        }

        @Test func showConflictsWithoutConflictNotesListsNothing() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)

                await model.showConflicts()

                #expect(model.isPresented)
                #expect(model.results.isEmpty)
            }
        }

        @Test func showConflictsSwitchesAnOpenSwitcherAndClearsItsQuery() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("plain")
                #expect(paths(model).contains("plain.md"))

                await model.showConflicts()

                #expect(model.isPresented)
                #expect(model.query.isEmpty)
                #expect(paths(model) == ["other (conflict).md", "plain (conflict).md"])
            }
        }

        @Test func showConflictsDoesNothingWithoutAFolder() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            let model = SwitcherModel(session: session)

            await model.showConflicts()

            #expect(!model.isPresented)
            #expect(!model.isConflictsOnly)
        }

        @Test func conflictsOnlyHasNoCreateTitleAndIgnoresCreate() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.showConflicts()

                model.setQuery("brand new")

                #expect(model.createTitle == nil)
                #expect(model.hints == [.close])
                #expect(await !model.createFromQuery())
                #expect(model.isPresented)
                let listed = await fixture.store.summaries().map(\.path.description)
                #expect(!listed.contains("brand-new.md"))
            }
        }

        @Test func showConflictsRescansAnUnwatchedFolder() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let access = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: access)
                let model = model(for: fixture)
                await model.toggle()
                await model.toggle()
                let reads = access.readCount

                await model.showConflicts()

                #expect(access.readCount > reads)
            }
        }

        @Test func conflictsOnlyEndsWhenTheSwitcherClosesAndTheNextToggleListsEverything() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.showConflicts()

                model.dismiss()
                #expect(!model.isConflictsOnly)

                await model.toggle()
                #expect(paths(model).count == 3)
            }
        }

        @Test func toggleClosesTheConflictsOnlySwitcher() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.showConflicts()

                await model.toggle()

                #expect(!model.isPresented)
                #expect(!model.isConflictsOnly)
            }
        }

        @Test func switchingTheStoreEndsConflictsOnly() async throws {
            try await withTemporaryRoot { root in
                try writeConflictFixture(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.showConflicts()

                model.setNotesStore(nil)

                #expect(!model.isPresented)
                #expect(!model.isConflictsOnly)
            }
        }

        // MARK: Create

        @Test func createFromQueryWritesTheTitleAndTagsAndCloses() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("Plan #work")

                let didCreate = await model.createFromQuery()

                #expect(didCreate)
                #expect(!model.isPresented)
                let bytes = try readNoteFile("plan.md", in: root)
                #expect(bytes.contains("work"))
                #expect(bytes.hasSuffix("# Plan\n"))
                #expect(fixture.session.content == .note(text: "# Plan\n", isDirty: false))
            }
        }

        @Test func createFromQueryWithOnlyTagsReturnsFalseAndCreatesNothing() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("#work")

                #expect(await model.createFromQuery() == false)
                #expect(model.isPresented)
                let files = try FileManager.default.contentsOfDirectory(atPath: root.path).filter {
                    $0.hasSuffix(".md")
                }
                #expect(files.isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aStoreFailureSetsTheMessageAndStaysOpen() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("Plan")
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                let didCreate = await model.createFromQuery()

                #expect(!didCreate)
                #expect(model.isPresented)
                #expect(model.message == .createFailed)
                model.setQuery("Plan B")
                #expect(model.message == nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aCreateWithARefusedLeaveClosesAndShowsTheBanner() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# A\n", in: root, modified: Self.modified(1_000))
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("sub/a.md"))
                fixture.session.edit("# A\nunsaved\n", revision: fixture.session.reloadRevision)
                let subfolder = root.appendingPathComponent("sub")
                try makeReadOnly(subfolder)
                defer { restorePermissions(subfolder) }
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("New")

                let didCreate = await model.createFromQuery()

                #expect(didCreate)
                #expect(!model.isPresented)
                #expect(fixture.session.banner == .leaveRefused)
            }
        }

        // MARK: Pinning

        private static let broken = "---\nid: nope\n---\n# Broken\n"

        @Test func togglePinSelectedPinsTheRowKeepsItSelectedAndMovesItToTheTop() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))
                #expect(model.canPinSelected)

                #expect(await model.togglePinSelected())

                #expect(paths(model) == ["old.md", "new.md", "mid.md"])
                #expect(model.selectedPath == (try NotePath("old.md")))
                #expect(model.results.first?.isPinned == true)
            }
        }

        @Test func togglePinSelectedWithAQueryKeepsThePosition() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# Plan\n", in: root, modified: Self.modified(1_000))
                try writeNoteFile("b.md", "# Zebra and a long plan\n", in: root, modified: Self.modified(2_000))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("plan")
                let before = paths(model)
                model.select(try NotePath(before[1]))

                #expect(await model.togglePinSelected())

                #expect(paths(model) == before)
                #expect(model.selectedPath == (try NotePath(before[1])))
            }
        }

        @Test func togglePinSelectedUnpinsTheNote() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("old.md"))
                #expect(await model.togglePinSelected())

                #expect(await model.togglePinSelected())

                #expect(model.results.allSatisfy { !$0.isPinned })
                #expect(paths(model).first == "old.md")
                #expect(model.selectedPath == (try NotePath("old.md")))
                #expect(!(try readNoteFile("old.md", in: root)).contains("pinned"))
            }
        }

        @Test func togglePinSelectedIgnoresTheKeyWhileTheTagFieldIsOpen() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()

                #expect(!model.canPinSelected)
                #expect(await model.togglePinSelected())

                expectSameBytes(try readNoteFile("new.md", in: root), "# Newest\n")
            }
        }

        @Test func togglePinSelectedRefusesRowsThatCannotBePinned() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("broken.md", Self.broken, in: root, modified: Self.modified(2_000))
                let file = try writeNoteFile("remote.md", "# Remote\n", in: root, modified: Self.modified(1_000))
                let availability = FakeContentAvailability()
                availability.setLocal(false, at: file)
                let fixture = await SessionFixture(root: root, contentAvailability: availability)
                let model = model(for: fixture)
                await model.toggle()

                for name in ["broken.md", "remote.md"] {
                    model.select(try NotePath(name))
                    #expect(!model.canPinSelected)
                    #expect(await model.togglePinSelected() == false)
                }
                expectSameBytes(try readNoteFile("broken.md", in: root), Self.broken)
                expectSameBytes(try readNoteFile("remote.md", in: root), "# Remote\n")
            }
        }

        @Test func togglePinSelectedWithoutASelectionReturnsFalse() async throws {
            try await withTemporaryRoot { root in
                try writeThreeNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("zzzzzz")

                #expect(!model.canPinSelected)
                #expect(await model.togglePinSelected() == false)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func togglePinSelectedReturnsFalseWhenTheWriteFails() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("sub/a.md", "# Acme\n", in: root, modified: Self.modified(1_000))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                let folder = root.appending(path: "sub")
                try makeReadOnly(folder)
                defer { restorePermissions(folder) }

                #expect(await model.togglePinSelected() == false)
                expectSameBytes(try readNoteFile("sub/a.md", in: root), "# Acme\n")
            }
        }

        // MARK: Tag editing

        private func writeTaggedNotes(in root: URL) throws {
            try writeNoteFile(
                "a.md",
                "---\ntags:\n  - Café\n  - work/x\n---\n# Alpha\n",
                in: root,
                modified: Self.modified(3_000)
            )
            try writeNoteFile("b.md", "# Beta\n", in: root, modified: Self.modified(2_000))
        }

        @Test func beginTagEditPrefillsTheTagsAsWritten() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.beginTagEdit()

                let field = try #require(model.tagField)
                #expect(field.path == (try NotePath("a.md")))
                expectSameBytes(field.text, "Café work/x")
                #expect(field.invalidNames.isEmpty)
                #expect(field.failure == nil)
            }
        }

        @Test func beginTagEditDoesNothingWithoutASelection() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("zzzzzz")

                model.beginTagEdit()

                #expect(model.tagField == nil)
            }
        }

        @Test func commitWritesTheTagsRefreshesAndKeepsTheNoteSelected() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("b.md"))
                model.beginTagEdit()
                model.setTagText("#new plan")

                await model.commitTagEdit()

                #expect(model.tagField == nil)
                #expect(model.isPresented)
                #expect(model.selectedPath == (try NotePath("b.md")))
                let tags = model.results.first { $0.path.description == "b.md" }?.tags.map(\.name)
                #expect(tags == ["new", "plan"])
                #expect(try readNoteFile("b.md", in: root).contains("plan"))
            }
        }

        @Test func invalidWordsAreNamedAndNothingIsWritten() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("b.md"))
                model.beginTagEdit()
                model.setTagText("ok a.b #")

                await model.commitTagEdit()

                #expect(model.tagField?.invalidNames == ["a.b", "#"])
                #expect(try readNoteFile("b.md", in: root) == "# Beta\n")
                model.setTagText("ok")
                #expect(model.tagField?.invalidNames.isEmpty == true)
            }
        }

        @Test func aMetadataEditErrorStaysOnTheField() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("b.md"))
                model.beginTagEdit()
                model.setTagText("x")
                try FileManager.default.removeItem(at: root.appendingPathComponent("b.md"))

                await model.commitTagEdit()

                #expect(model.tagField?.failure == .notFound)
                #expect(model.tagField?.text == "x")
                model.setTagText("y")
                #expect(model.tagField?.failure == nil)
            }
        }

        @Test func anUnreadableRowReportsUnreadable() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                try Data([0xFF, 0xFE, 0xFD]).write(to: root.appendingPathComponent("bad.md"))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("bad.md"))
                model.beginTagEdit()
                model.setTagText("x")

                await model.commitTagEdit()

                #expect(model.tagField?.failure == .unreadable)
            }
        }

        @Test func escapeCancelsTheFieldBeforeTheSwitcher() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()

                #expect(model.handleEscape())
                #expect(model.tagField == nil)
                #expect(model.isPresented)

                #expect(model.handleEscape())
                #expect(!model.isPresented)
            }
        }

        @Test func keysAreIgnoredWhileTheFieldIsOpen() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.setQuery("Alpha")
                let selected = model.selectedPath
                model.beginTagEdit()
                let content = fixture.session.content
                let shownRevision = fixture.session.shownNoteRevision

                model.moveSelection(by: 1)
                model.select(try NotePath("b.md"))
                let didOpen = await model.openSelected()
                let didCreate = await model.createFromQuery()

                #expect(model.selectedPath == selected)
                #expect(!didOpen)
                #expect(!didCreate)
                #expect(model.isPresented)
                #expect(fixture.session.content == content)
                #expect(fixture.session.shownNoteRevision == shownRevision)
                let files = try FileManager.default.contentsOfDirectory(atPath: root.path).filter {
                    $0.hasSuffix(".md")
                }
                #expect(Set(files) == ["a.md", "b.md"])
            }
        }

        @Test func selectIgnoresRowsOutsideTheResultsAndMovesTheSelectionWithoutAField() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.select(try NotePath("missing.md"))
                #expect(model.selectedPath == model.results.first?.path)

                model.select(try NotePath("b.md"))
                #expect(model.selectedPath?.description == "b.md")
            }
        }

        @Test func createTitleIsTheQuerysTextWords() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                #expect(model.createTitle == nil)
                model.setQuery("#work")
                #expect(model.createTitle == nil)
                model.setQuery("new idea #work")
                #expect(model.createTitle == "new idea")
            }
        }

        @Test func switchingTheStoreClosesAnOpenSwitcherAndShowsOnlyTheNewFolder() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let otherRoot = root.appendingPathComponent("other", isDirectory: true)
                try FileManager.default.createDirectory(at: otherRoot, withIntermediateDirectories: true)
                try writeNoteFile("z.md", "# Zulu\n", in: otherRoot, modified: Self.modified(1_000))
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()
                #expect(!model.results.isEmpty)

                let otherStore = makeStore(root: otherRoot)
                try await otherStore.scan()
                model.setNotesStore(otherStore)

                #expect(!model.isPresented)
                #expect(model.tagField == nil)
                #expect(model.results.isEmpty)
                #expect(model.selectedPath == nil)

                await model.refresh()
                #expect(paths(model) == ["z.md"])
            }
        }

        @Test func switchingToNoStoreClosesTheSwitcherAndToggleDoesNothing() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.setNotesStore(nil)
                #expect(!model.isPresented)

                await model.toggle()
                #expect(!model.isPresented)
                #expect(model.results.isEmpty)
            }
        }

        @Test func settingTheSameStoreKeepsTheOpenSwitcher() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()

                model.setNotesStore(fixture.store)

                #expect(model.isPresented)
                #expect(!model.results.isEmpty)
            }
        }

        @Test func beginTagEditAgainOnTheSameRowKeepsTheTypedText() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()
                model.setTagText("typed")

                model.beginTagEdit()

                #expect(model.tagField?.text == "typed")
            }
        }

        @Test func anEmptyFieldRemovesAllTagsAndClosesTheField() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()
                model.setTagText("")

                await model.commitTagEdit()

                #expect(model.tagField == nil)
                #expect(model.results.first { $0.path.description == "a.md" }?.tags.isEmpty == true)
                #expect(!(try readNoteFile("a.md", in: root)).contains("Café"))
            }
        }

        @Test func aCommitWithTheSameTagsClosesTheFieldAndLeavesTheFileAlone() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let before = try readNoteFile("a.md", in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()

                await model.commitTagEdit()

                #expect(model.tagField == nil)
                expectSameBytes(try readNoteFile("a.md", in: root), before)
            }
        }

        @Test func dismissClosesTheField() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()

                model.dismiss()

                #expect(model.tagField == nil)
            }
        }

        @Test func aRefreshKeepsTheFieldOnTheSelectedRow() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.select(try NotePath("b.md"))
                model.beginTagEdit()
                let all = model.results

                model.apply(all, revision: fixture.session.indexRevision)

                #expect(model.tagField?.path.description == "b.md")
                #expect(model.selectedPath?.description == "b.md")
            }
        }

        @Test func aRefreshWithoutTheFieldsNoteCancelsTheField() async throws {
            try await withTemporaryRoot { root in
                try writeTaggedNotes(in: root)
                let fixture = await SessionFixture(root: root)
                let model = model(for: fixture)
                await model.toggle()
                model.beginTagEdit()
                let others = model.results.filter { $0.path.description != "a.md" }

                model.apply(others, revision: fixture.session.indexRevision)

                #expect(model.tagField == nil)
            }
        }
    }

    @MainActor
    @Suite(.serialized)
    struct SwitcherModelConcurrencyTests {
        @Test func aReopeningShowsThePreviousListBeforeItsRescanFinishes() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                await model.toggle()
                gate.holdNext(.reading)

                let reopening = Task { await model.toggle() }
                await gate.waitUntilHeld()

                #expect(model.isPresented)
                #expect(model.results.contains { $0.path.description == "a.md" })
                gate.release()
                await reopening.value
            }
        }

        @Test func aSecondCreateWhileTheFirstIsHeldCreatesNothing() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.setQuery("Plan")
                gate.holdNext(.writing)

                let first = Task { await model.createFromQuery() }
                await gate.waitUntilHeld()
                _ = await model.createFromQuery()
                gate.release()
                _ = await first.value

                let files = try FileManager.default.contentsOfDirectory(atPath: root.path).filter {
                    $0.hasSuffix(".md")
                }
                #expect(files == ["plan.md"])
            }
        }

        @Test func aToggleDismissedWhileItsRescanIsInFlightStaysClosed() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                await model.toggle()
                gate.holdNext(.reading)

                let opening = Task { await model.toggle() }
                await gate.waitUntilHeld()
                model.dismiss()
                gate.release()
                await opening.value

                #expect(!model.isPresented)
            }
        }

        @Test func aToggleDismissedAndReopenedWhileItsRescanIsInFlightLeavesTheReopeningOpen() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                await model.toggle()
                gate.holdNext(.reading)

                let first = Task { await model.toggle() }
                await gate.waitUntilHeld()
                model.dismiss()
                let second = Task { await model.toggle() }
                await waitUntil { model.isPresented }
                model.setQuery("a")
                gate.release()
                await first.value
                await second.value

                #expect(model.isPresented)
                #expect(model.query == "a")
                #expect(model.results.map(\.path.description) == ["a.md"])
            }
        }

        @Test func anOpenThatFinishesAfterAReopeningLeavesTheReopeningOpen() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# A\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                gate.holdNext(.reading)

                let opening = Task { await model.openSelected() }
                await gate.waitUntilHeld()
                model.dismiss()
                let reopening = Task { await model.toggle() }
                await waitUntil { model.isPresented }
                gate.release()

                #expect(await opening.value)
                await reopening.value
                #expect(model.isPresented)
            }
        }

        @Test func aCreateThatFinishesAfterAReopeningLeavesTheReopeningOpen() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.setQuery("Plan")
                gate.holdNext(.writing)

                let creating = Task { await model.createFromQuery() }
                await gate.waitUntilHeld()
                model.dismiss()
                let reopening = Task { await model.toggle() }
                await waitUntil { model.isPresented }
                gate.release()

                #expect(await creating.value)
                await reopening.value
                #expect(model.isPresented)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedCreateThatFinishesAfterAReopeningSetsNoMessage() async throws {
            try await withTemporaryRoot { root in
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.setQuery("Plan")
                gate.holdNext(.writing)
                let creating = Task { await model.createFromQuery() }
                await gate.waitUntilHeld()
                try makeReadOnly(root)
                defer { restorePermissions(root) }

                model.dismiss()
                let reopening = Task { await model.toggle() }
                await waitUntil { model.isPresented }
                gate.release()
                #expect(await creating.value == false)
                await reopening.value

                #expect(model.isPresented)
                #expect(model.message == nil)
            }
        }

        @Test func aSecondCommitWhileTheFirstIsHeldDoesNothing() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# Alpha\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.beginTagEdit()
                model.setTagText("one")
                gate.holdNext(.writing)

                let first = Task { await model.commitTagEdit() }
                await gate.waitUntilHeld()
                model.setTagText("two")
                await model.commitTagEdit()
                gate.release()
                await first.value

                let bytes = try readNoteFile("a.md", in: root)
                #expect(bytes.contains("one"))
                #expect(!bytes.contains("two"))
            }
        }

        @Test func aCommitThatFinishesAfterEscapeLeavesTheSwitcherAlone() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# Alpha\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.beginTagEdit()
                model.setTagText("one")
                gate.holdNext(.writing)

                let commit = Task { await model.commitTagEdit() }
                await gate.waitUntilHeld()
                #expect(model.handleEscape())
                gate.release()
                await commit.value
                await model.refresh()

                #expect(model.tagField == nil)
                #expect(model.isPresented)
                #expect(model.results.first?.tags.map(\.name) == ["one"])
                #expect(try readNoteFile("a.md", in: root).contains("one"))
            }
        }

        @Test func aCommitThatFinishesAfterTheFieldMovedToAnotherRowLeavesThatField() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("a.md", "# Alpha\n", in: root, modified: Date(timeIntervalSince1970: 2_000))
                try writeNoteFile("b.md", "# Beta\n", in: root, modified: Date(timeIntervalSince1970: 1_000))
                let gate = GatedFileAccess()
                let fixture = await SessionFixture(root: root, fileAccess: gate)
                let model = SwitcherModel(session: fixture.session)
                model.setNotesStore(fixture.store)
                await model.toggle()
                model.beginTagEdit()
                model.setTagText("one")
                gate.holdNext(.writing)

                let commit = Task { await model.commitTagEdit() }
                await gate.waitUntilHeld()
                _ = model.handleEscape()
                model.select(try NotePath("b.md"))
                model.beginTagEdit()
                model.setTagText("typed")
                gate.release()
                await commit.value

                #expect(model.tagField?.path == (try NotePath("b.md")))
                #expect(model.tagField?.text == "typed")
            }
        }
    }
#endif
