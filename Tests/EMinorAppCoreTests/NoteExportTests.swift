#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct NoteExportTests {
        private static let timeZone = TimeZone(secondsFromGMT: 3600) ?? .gmt
        private static let createdAt = Date(timeIntervalSince1970: 1_800_000_000)

        @Test(arguments: ["", " ", "\n\n", "\t \n"])
        func whitespaceOnlyTextIsNotExportable(text: String) {
            #expect(!NoteExport.isExportable(text))
        }

        @Test(arguments: ["a", "  # Title\n", "\n\n.\n"])
        func visibleTextIsExportable(text: String) {
            #expect(NoteExport.isExportable(text))
        }

        @Test(arguments: [
            (path: "plan.md", fileExtension: "md", expected: "plan.md"),
            (path: "plan.md", fileExtension: "pdf", expected: "plan.pdf"),
            (path: "v1.2 plan.md", fileExtension: "pdf", expected: "v1.2 plan.pdf"),
            (path: "Plan.MD", fileExtension: "md", expected: "Plan.md"),
            (path: "work/clients/acme.md", fileExtension: "pdf", expected: "acme.pdf"),
        ])
        func existingNoteKeepsItsFileNameStem(path: String, fileExtension: String, expected: String) throws {
            let name = NoteExport.suggestedFileName(
                notePath: try NotePath(path),
                text: "# Other title\n",
                fileExtension: fileExtension,
                createdAt: Self.createdAt,
                timeZone: Self.timeZone
            )
            expectSameBytes(name, expected)
        }

        @Test(arguments: [
            (text: "# Plan for Q3\n\nBody", expected: "plan-for-q3.md"),
            (text: "Café au lait\n", expected: "café-au-lait.md"),
            (text: "# CON\n", expected: "con-note.md"),
            (text: "no heading\nbody", expected: "no-heading.md"),
            (text: "# ???\n", expected: "2027-01-15-090000.md"),
            (text: "\n\n", expected: "2027-01-15-090000.md"),
        ])
        func newNoteUsesTheSlugOfItsTitle(text: String, expected: String) {
            let name = NoteExport.suggestedFileName(
                notePath: nil,
                text: text,
                fileExtension: "md",
                createdAt: Self.createdAt,
                timeZone: Self.timeZone
            )
            expectSameBytes(name, expected)
        }

        @Test
        func rootAndNestedDestinationsAreInside() async throws {
            try await withTemporaryRoot { root in
                let nested = root.appending(path: "work/clients", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                #expect(NoteExport.isInsideNotesFolder(root, notesRoot: root))
                #expect(NoteExport.isInsideNotesFolder(nested, notesRoot: root))
                #expect(NoteExport.isInsideNotesFolder(nested.appending(path: "new.md"), notesRoot: root))
                #expect(NoteExport.isInsideNotesFolder(root.appending(path: "later/new.pdf"), notesRoot: root))
            }
        }

        @Test
        func siblingWithTheSamePrefixIsOutside() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "Notes", directoryHint: .isDirectory)
                let archive = parent.appending(path: "Notes Archive", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
                #expect(!NoteExport.isInsideNotesFolder(archive, notesRoot: notes))
                #expect(!NoteExport.isInsideNotesFolder(archive.appending(path: "a.md"), notesRoot: notes))
                #expect(!NoteExport.isInsideNotesFolder(parent, notesRoot: notes))
            }
        }

        @Test
        func trailingSlashDoesNotMatter() async throws {
            try await withTemporaryRoot { root in
                let withSlash = URL(filePath: root.path(percentEncoded: false) + "/", directoryHint: .isDirectory)
                #expect(NoteExport.isInsideNotesFolder(withSlash, notesRoot: root))
                #expect(NoteExport.isInsideNotesFolder(root.appending(path: "a.md"), notesRoot: withSlash))
            }
        }

        @Test
        func symlinkedRootIsResolved() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "notes", directoryHint: .isDirectory)
                let link = parent.appending(path: "link", directoryHint: .notDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: notes)
                #expect(NoteExport.isInsideNotesFolder(link.appending(path: "new.md"), notesRoot: notes))
                #expect(NoteExport.isInsideNotesFolder(notes.appending(path: "new.md"), notesRoot: link))
            }
        }

        @Test
        func caseAndNormalisationDifferencesCountAsInside() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "Café Notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                let upper = parent.appending(path: "CAFÉ NOTES/a.md")
                let decomposed = parent.appending(path: "Cafe\u{301} Notes/a.md")
                #expect(NoteExport.isInsideNotesFolder(upper, notesRoot: notes))
                #expect(NoteExport.isInsideNotesFolder(decomposed, notesRoot: notes))
            }
        }

        @Test
        func startingFolderIsNilWithoutARememberedFolder() {
            let notes = URL(filePath: "/tmp/eminor-notes", directoryHint: .isDirectory)
            let result = NoteExport.startingFolder(
                remembered: nil,
                notesRoot: notes,
                documents: URL(filePath: "/tmp/someone/Documents")
            )
            #expect(result == nil)
        }

        @Test
        func startingFolderIsNilOutsideTheNotesFolder() {
            let result = NoteExport.startingFolder(
                remembered: URL(filePath: "/tmp/eminor-exports", directoryHint: .isDirectory),
                notesRoot: URL(filePath: "/tmp/eminor-notes", directoryHint: .isDirectory),
                documents: URL(filePath: "/tmp/someone/Documents")
            )
            #expect(result == nil)
        }

        @Test
        func startingFolderIsNilWithoutNotesRoot() {
            let result = NoteExport.startingFolder(
                remembered: URL(filePath: "/tmp/eminor-exports", directoryHint: .isDirectory),
                notesRoot: nil,
                documents: URL(filePath: "/tmp/someone/Documents")
            )
            #expect(result == nil)
        }

        @Test
        func rememberedFolderInsideTheNotesFolderGivesDocuments() {
            let documents = URL(filePath: "/tmp/someone/Documents", directoryHint: .isDirectory)
            let result = NoteExport.startingFolder(
                remembered: URL(filePath: "/tmp/eminor-notes/work", directoryHint: .isDirectory),
                notesRoot: URL(filePath: "/tmp/eminor-notes", directoryHint: .isDirectory),
                documents: documents
            )
            #expect(result == documents)
        }

        @Test
        func documentsInsideTheNotesFolderLeaveTheSheetsChoice() {
            let result = NoteExport.startingFolder(
                remembered: URL(filePath: "/tmp/someone/Documents/Notes", directoryHint: .isDirectory),
                notesRoot: URL(filePath: "/tmp/someone/Documents", directoryHint: .isDirectory),
                documents: URL(filePath: "/tmp/someone/Documents", directoryHint: .isDirectory)
            )
            #expect(result == nil)
        }

        @Test(arguments: ["\u{A0}", "\u{2028}", "\u{2029}", " \u{3000}\n"])
        func unicodeWhitespaceOnlyTextIsNotExportable(text: String) {
            #expect(!NoteExport.isExportable(text))
        }

        @Test(arguments: ["\u{200B}", "\u{FEFF}", "\u{200B}a"])
        func zeroWidthCharactersCountAsText(text: String) {
            #expect(NoteExport.isExportable(text))
        }

        @Test
        func danglingSymlinkInsideTheNotesFolderIsInside() async throws {
            try await withTemporaryRoot { root in
                let link = root.appending(path: "dangling.md")
                try FileManager.default.createSymbolicLink(
                    at: link,
                    withDestinationURL: root.appending(path: "nowhere/target.md")
                )
                #expect(NoteExport.isInsideNotesFolder(link, notesRoot: root))
            }
        }

        @Test
        func missingNotesRootContainsItsDescendants() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "absent", directoryHint: .isDirectory)
                #expect(NoteExport.isInsideNotesFolder(notes.appending(path: "a.md"), notesRoot: notes))
                #expect(!NoteExport.isInsideNotesFolder(parent.appending(path: "a.md"), notesRoot: notes))
            }
        }

        @Test
        func parentComponentsAreResolvedBeforeComparing() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(
                    at: notes.appending(path: "sub"),
                    withIntermediateDirectories: true
                )
                let escaping = URL(filePath: notes.path(percentEncoded: false) + "/sub/../../outside.md")
                let reentering = URL(filePath: notes.path(percentEncoded: false) + "/sub/../../notes/in.md")
                #expect(!NoteExport.isInsideNotesFolder(escaping, notesRoot: notes))
                #expect(NoteExport.isInsideNotesFolder(reentering, notesRoot: notes))
            }
        }

        @Test
        func veryLongTitleGivesAFileNameWithinTheLimit() {
            let name = NoteExport.suggestedFileName(
                notePath: nil,
                text: "# " + String(repeating: "word ", count: 200),
                fileExtension: "pdf",
                createdAt: Self.createdAt,
                timeZone: Self.timeZone
            )
            #expect(name.utf8.count <= 255)
            #expect(name.hasSuffix(".pdf"))
        }
    }
#endif
