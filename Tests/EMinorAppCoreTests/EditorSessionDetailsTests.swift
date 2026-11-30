#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct EditorSessionDetailsTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let existing =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\ntags: [work]\n---\n# Acme\n"

        private func openAcme(in root: URL) async throws -> SessionFixture {
            try writeNoteFile("acme.md", Self.existing, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath("acme.md"))
            return fixture
        }

        private func summary(_ details: EditorSession.ShownNoteDetails) -> (NoteSummary, Bool, EditorSession.Banner?)? {
            guard case .summary(let value, let isDirty, let banner) = details else {
                return nil
            }
            return (value, isDirty, banner)
        }

        @Test func noNoteBeforeAFolderIsSet() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            #expect(await session.shownNoteDetails() == .noNote)
        }

        @Test func anOpenedNoteGivesItsSummary() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let details = try #require(summary(await fixture.session.shownNoteDetails()))
                #expect(details.0.path == (try NotePath("acme.md")))
                #expect(details.0.tags.map(\.name) == ["work"])
                #expect(details.0.id?.shortID.isEmpty == false)
                #expect(details.1 == false)
                #expect(details.2 == nil)
            }
        }

        @Test func aSaveIsReflectedInTheUpdatedDate() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let before = try #require(summary(await fixture.session.shownNoteDetails())).0.updated

                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                #expect(await fixture.session.saveNow())

                let after = try #require(summary(await fixture.session.shownNoteDetails())).0.updated
                #expect(after > before)
            }
        }

        @Test func anOutsideChangeAndReloadShowsTheNewTags() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let changed = Self.existing.replacingOccurrences(of: "[work]", with: "[home]")
                try writeNoteFile("acme.md", changed, in: root, modified: Date(timeIntervalSince1970: 2_000))

                await fixture.session.panelDidShow()

                let details = try #require(summary(await fixture.session.shownNoteDetails()))
                #expect(details.0.tags.map(\.name) == ["home"])
                #expect(details.0.updated == Date(timeIntervalSince1970: 2_000))
            }
        }

        @Test func aNewNoteHasNoFile() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                try await fixture.session.newNote()
                #expect(await fixture.session.shownNoteDetails() == .noFile)
            }
        }

        @Test func aDeletedNoteIsDeletedElsewhere() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try FileManager.default.removeItem(at: root.appendingPathComponent("acme.md"))
                await fixture.session.panelDidShow()
                #expect(await fixture.session.shownNoteDetails() == .deletedElsewhere)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func aDeletedNoteStaysDeletedAfterARefusedLeave() async throws {
            try await withTemporaryRoot { root in
                try writeNoteFile("b.md", "# B\n", in: root, modified: Self.past)
                let fixture = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\nunsaved\n", revision: fixture.session.reloadRevision)
                try FileManager.default.removeItem(at: root.appendingPathComponent("acme.md"))
                await fixture.session.panelDidShow()
                try makeReadOnly(root)

                await #expect(throws: LeaveError.couldNotSave) {
                    try await fixture.session.open(try NotePath("b.md"))
                }

                #expect(fixture.session.banner == .leaveRefused)
                #expect(await fixture.session.shownNoteDetails() == .deletedElsewhere)
            }
        }

        @Test func invalidUTF8GivesUnavailableWithTheEditorsTitle() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try Data([0xFF, 0xFE, 0x00, 0xC3, 0x28]).write(to: root.appendingPathComponent("acme.md"))

                #expect(await fixture.session.shownNoteDetails() == .unavailable(title: "Acme"))
            }
        }

        @Test func aFileRemovedBeforeTheReadIsUnavailableWithTheEditorsTitle() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try FileManager.default.removeItem(at: root.appendingPathComponent("acme.md"))

                #expect(await fixture.session.shownNoteDetails() == .unavailable(title: "Acme"))
            }
        }

        @Test func askingNeverBumpsTheIndexRevision() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                let revision = fixture.session.indexRevision

                _ = await fixture.session.shownNoteDetails()
                _ = await fixture.session.shownNoteDetails()

                #expect(fixture.session.indexRevision == revision)
            }
        }

        @Test func theSnapshotCarriesUnsavedChanges() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)

                let details = try #require(summary(await fixture.session.shownNoteDetails()))
                #expect(details.1)
                #expect(details.2 == nil)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func theSnapshotCarriesTheBanner() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                defer { restorePermissions(root) }
                fixture.session.edit("# Acme\nmore\n", revision: fixture.session.reloadRevision)
                try makeReadOnly(root)
                #expect(await fixture.session.saveNow() == false)

                let details = try #require(summary(await fixture.session.shownNoteDetails()))
                #expect(details.1)
                #expect(details.2 == .saveFailed)
            }
        }
    }
#endif
