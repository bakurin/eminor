#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct EditorSessionExportTests {
        private static let past = Date(timeIntervalSince1970: 1_000)
        private static let existing =
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ncreated: 2026-01-01T00:00:00Z\n---\n# Acme\n"

        private func openAcme(in root: URL) async throws -> SessionFixture {
            try writeNoteFile("acme.md", Self.existing, in: root, modified: Self.past)
            let fixture = await SessionFixture(root: root)
            try await fixture.session.open(try NotePath("acme.md"))
            return fixture
        }

        @Test func noNoteIsShownBeforeAFolderIsSet() async {
            let session = EditorSession(clock: ManualClock(), uiState: InMemoryUIState())
            await session.setNotesFolder(nil, folderKey: "none")
            #expect(session.shownNotePath == nil)
        }

        @Test func aLoadedNoteGivesItsPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                #expect(fixture.session.shownNotePath == (try NotePath("acme.md")))
            }
        }

        @Test func aRenameElsewhereThatTheSessionFollowedGivesTheNewPath() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try FileManager.default.moveItem(
                    at: root.appending(path: "acme.md", directoryHint: .notDirectory),
                    to: root.appending(path: "renamed.md", directoryHint: .notDirectory)
                )

                await fixture.session.panelDidShow()

                #expect(fixture.session.shownNotePath == (try NotePath("renamed.md")))
            }
        }

        @Test func aNewNoteWithoutAFileGivesNil() async throws {
            try await withTemporaryRoot { root in
                let fixture = await SessionFixture(root: root)
                try await fixture.session.newNote()
                #expect(fixture.session.shownNotePath == nil)
            }
        }

        @Test func aNoteDeletedElsewhereGivesNil() async throws {
            try await withTemporaryRoot { root in
                let fixture = try await openAcme(in: root)
                try FileManager.default.removeItem(at: root.appending(path: "acme.md", directoryHint: .notDirectory))

                await fixture.session.panelDidShow()

                #expect(fixture.session.banner == .deletedElsewhere)
                #expect(fixture.session.shownNotePath == nil)
            }
        }
    }
#endif
