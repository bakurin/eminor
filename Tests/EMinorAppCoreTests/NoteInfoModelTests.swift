#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct NoteInfoModelTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
        private static let acme = "---\nid: \(id)\ncreated: 2026-01-01T00:00:00Z\ntags: [work]\n---\n# Acme\n"

        private func openAcme(
            in root: URL,
            fileAccess: some FileAccessCoordinating = PassThroughFileAccess()
        ) async throws -> (SessionFixture, NoteInfoModel) {
            try writeNoteFile("acme.md", Self.acme, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root, fileAccess: fileAccess)
            try await fixture.session.open(try NotePath("acme.md"))
            return (fixture, NoteInfoModel(session: fixture.session))
        }

        private func statuses(_ model: NoteInfoModel) -> [NoteInfoStatus]? {
            guard case .note(_, let statuses) = model.content else {
                return nil
            }
            return statuses
        }

        private func summary(_ model: NoteInfoModel) -> NoteSummary? {
            guard case .note(let summary, _) = model.content else {
                return nil
            }
            return summary
        }

        // MARK: Content

        @Test func aPlainNoteHasASummaryAndNoStatuses() async throws {
            try await withTemporaryRoot { root in
                let (_, model) = try await openAcme(in: root)

                await model.present()

                #expect(model.isPresented)
                #expect(summary(model)?.path == (try NotePath("acme.md")))
                #expect(summary(model)?.tags.map(\.name) == ["work"])
                #expect(statuses(model) == [])
            }
        }

        @Test func aConflictNoteIsMarked() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile(
                    "acme (conflict).md",
                    "---\nconflict-of: \(Self.id)\n---\n# Acme\n",
                    in: root,
                    modified: Self.past
                )
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("acme (conflict).md"))
                let model = NoteInfoModel(session: fixture.session)

                await model.present()

                #expect(statuses(model) == [.conflictNote])
            }
        }

        @Test func invalidFrontmatterIsMarked() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("bad.md", "---\nid: not-a-uuid\n---\n# Bad\n", in: root, modified: Self.past)
                let fixture = await SessionFixture(root: root)
                try await fixture.session.open(try NotePath("bad.md"))
                let model = NoteInfoModel(session: fixture.session)

                await model.present()

                #expect(statuses(model) == [.frontmatterInvalid])
            }
        }

        @Test func anEditWaitingForAutosaveIsUnsavedChanges() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)

                await model.present()

                #expect(statuses(model) == [.unsavedChanges])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aFailedSaveHidesUnsavedChanges() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                #expect(await fixture.session.saveNow() == false)

                await model.present()

                #expect(statuses(model) == [.saveFailed])
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aRefusedLeaveIsASaveFailure() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let (fixture, model) = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                await #expect(throws: LeaveError.couldNotSave) {
                    try await fixture.session.open(try NotePath("b.md"))
                }
                #expect(fixture.session.banner == .leaveRefused)

                await model.present()

                #expect(statuses(model) == [.saveFailed])
            }
        }

        @Test func aSavedConflictNamesTheConflictNote() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmine\n", revision: fixture.session.reloadRevision)
                try writeNoteFile("acme.md", Self.acme + "other\n", in: root, modified: Self.past)
                await fixture.session.panelDidShow()
                #expect(await fixture.session.saveNow())
                guard case .conflictSaved(let conflictPath) = fixture.session.banner else {
                    Issue.record("expected a conflict banner")
                    return
                }

                await model.present()

                #expect(statuses(model) == [.conflictSaved(conflictPath)])
            }
        }

        @Test func aNewNoteIsNotSaved() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                try await fixture.session.newNote()
                let model = NoteInfoModel(session: fixture.session)

                await model.present()

                #expect(model.isPresented)
                #expect(model.content == .notSaved)
            }
        }

        @Test func aDeletedNoteIsDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                try FileManager.default.removeItem(at: root.appendingPathComponent("acme.md"))
                await fixture.session.panelDidShow()

                await model.present()

                #expect(model.content == .deletedElsewhere)
            }
        }

        @Test func anUnreadableFileIsUnavailableWithTheEditorsTitle() async throws {
            try await withTemporaryRoot { root in
                let (_, model) = try await openAcme(in: root)
                try Data([0xFF, 0xFE, 0x00, 0xC3, 0x28]).write(to: root.appendingPathComponent("acme.md"))

                await model.present()

                #expect(model.content == .unavailable(title: "Acme"))
            }
        }

        @Test func withoutANoteItStaysClosed() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            let model = NoteInfoModel(session: session)

            await model.present()

            #expect(!model.isPresented)
            #expect(model.content == nil)
        }

        // MARK: Lifecycle

        @Test func aReloadOfTheSameNoteUpdatesTheRowsAndStaysOpen() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                await model.present()
                let changed = Self.acme.replacingOccurrences(of: "[work]", with: "[home]")
                try writeNoteFile("acme.md", changed, in: root, modified: Date(timeIntervalSince1970: 2_000))
                await fixture.session.panelDidShow()

                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(summary(model)?.tags.map(\.name) == ["home"])
                #expect(summary(model)?.updated == Date(timeIntervalSince1970: 2_000))
            }
        }

        @Test func thePinnedStateIsReportedAndRefreshedAfterAPin() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                await model.present()
                #expect(summary(model)?.isPinned == false)

                try await fixture.session.setPinned(true, of: try NotePath("acme.md"))
                await model.sessionDidChange()

                #expect(model.isPresented)
                #expect(summary(model)?.isPinned == true)
            }
        }

        @Test func anEditShowsUnsavedChangesWhileOpen() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                await model.present()
                #expect(statuses(model) == [])

                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                await model.sessionDidChange()

                #expect(statuses(model) == [.unsavedChanges])
            }
        }

        @Test func showingAnotherNoteClosesIt() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let (fixture, model) = try await openAcme(in: root)
                await model.present()

                try await fixture.session.open(try NotePath("b.md"))
                await model.sessionDidChange()

                #expect(!model.isPresented)
                #expect(model.content == nil)
            }
        }

        @Test func dismissClearsTheContent() async throws {
            try await withTemporaryRoot { root in
                let (_, model) = try await openAcme(in: root)
                await model.present()

                model.dismiss()

                #expect(!model.isPresented)
                #expect(model.content == nil)
            }
        }

        @Test func reopeningNeverShowsThePreviousNote() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let gated = GatedFileAccess()
                let (fixture, model) = try await openAcme(in: root, fileAccess: gated)
                await model.present()
                model.dismiss()
                try await fixture.session.open(try NotePath("b.md"))

                gated.holdNext(.reading)
                let presenting = Task { await model.present() }
                await gated.waitUntilHeld()
                #expect(!model.isPresented)
                #expect(model.content == nil)
                gated.release()
                await presenting.value

                #expect(summary(model)?.path == (try NotePath("b.md")))
            }
        }

        @Test func aPresentationDismissedWhileReadingStaysClosed() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (_, model) = try await openAcme(in: root, fileAccess: gated)
                gated.holdNext(.reading)
                let presenting = Task { await model.present() }
                await gated.waitUntilHeld()

                model.dismiss()
                gated.release()
                await presenting.value

                #expect(!model.isPresented)
                #expect(model.content == nil)
            }
        }

        @Test func aRefreshDismissedWhileReadingIsDropped() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (_, model) = try await openAcme(in: root, fileAccess: gated)
                await model.present()
                gated.holdNext(.reading)
                let refreshing = Task { await model.refresh() }
                await gated.waitUntilHeld()

                model.dismiss()
                gated.release()
                await refreshing.value

                #expect(!model.isPresented)
                #expect(model.content == nil)
            }
        }

        @Test func overlappingRefreshesEndOnTheNewestSnapshot() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (fixture, model) = try await openAcme(in: root, fileAccess: gated)
                await model.present()
                gated.holdNext(.reading)
                let first = Task { await model.refresh() }
                await gated.waitUntilHeld()
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                let second = Task { await model.refresh() }

                gated.release()
                await first.value
                await second.value

                #expect(statuses(model) == [.unsavedChanges])
            }
        }

        @Test func aClosedModelReadsNoFiles() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (fixture, model) = try await openAcme(in: root, fileAccess: gated)
                let reads = gated.readCount

                await model.sessionDidChange()
                await model.refresh()
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                await model.sessionDidChange()

                #expect(gated.readCount == reads)
                #expect(!model.isPresented)
            }
        }

        @Test func presentingWhileOpenReadsNothingAgain() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (_, model) = try await openAcme(in: root, fileAccess: gated)
                await model.present()
                let reads = gated.readCount

                await model.present()

                #expect(gated.readCount == reads)
                #expect(model.isPresented)
            }
        }

        @Test func presentingWhileOpeningReadsNothingAgain() async throws {
            try await withTemporaryRoot { root in
                let gated = GatedFileAccess()
                let (_, model) = try await openAcme(in: root, fileAccess: gated)
                gated.holdNext(.reading)
                let presenting = Task { await model.present() }
                await gated.waitUntilHeld()
                #expect(model.isOpening)
                let reads = gated.readCount

                await model.present()
                gated.release()
                await presenting.value

                #expect(gated.readCount == reads)
                #expect(model.isPresented)
                #expect(!model.isOpening)
            }
        }

        @Test func aRefreshWithoutANoteClosesIt() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                await model.present()
                await fixture.session.setNotesFolder(nil, folderKey: "none")

                await model.refresh()

                #expect(!model.isPresented)
                #expect(model.content == nil)
            }
        }

        @Test func losingTheNoteClosesItOnTheNextChange() async throws {
            try await withTemporaryRoot { root in
                let (fixture, model) = try await openAcme(in: root)
                await model.present()
                await fixture.session.setNotesFolder(nil, folderKey: "none")

                await model.sessionDidChange()

                #expect(!model.isPresented)
            }
        }
    }
#endif
