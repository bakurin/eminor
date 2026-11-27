#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct NotesFolderSetupTests {
        private func makeDirectory(_ path: String, in root: URL) throws {
            try FileManager.default.createDirectory(
                at: root.appending(path: path, directoryHint: .isDirectory),
                withIntermediateDirectories: true
            )
        }

        private func exists(_ url: URL) -> Bool {
            FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        }

        private func configText(_ store: ConfigStore) throws -> String {
            String(decoding: try Data(contentsOf: store.fileURL), as: UTF8.self)
        }

        @Test func suggestsICloudDriveNotesWhenAvailable() async throws {
            try await withTemporaryRoot { home in
                try makeDirectory("Library/Mobile Documents/com~apple~CloudDocs", in: home)
                let folder = NotesFolderSetup.suggestedFolder(homeDirectory: home)
                #expect(folder.path(percentEncoded: false).hasSuffix("/com~apple~CloudDocs/Notes/"))
            }
        }

        @Test func suggestsHomeNotesWithoutICloudDrive() async throws {
            try await withTemporaryRoot { home in
                let folder = NotesFolderSetup.suggestedFolder(homeDirectory: home)
                #expect(
                    folder.standardizedFileURL.path(percentEncoded: false) == home.path(percentEncoded: false)
                        + "Notes/"
                )
            }
        }

        @Test func preparingCreatesAMissingFolder() async throws {
            try await withTemporaryRoot { home in
                let folder = try NotesFolderSetup.prepareSuggestedFolder(homeDirectory: home)
                #expect(exists(folder))
            }
        }

        @Test func preparingLeavesAnExistingFolderAlone() async throws {
            try await withTemporaryRoot { home in
                try makeDirectory("Notes", in: home)
                try writeNoteFile("keep.md", "# Keep\n", in: home.appending(path: "Notes"))
                let folder = try NotesFolderSetup.prepareSuggestedFolder(homeDirectory: home)
                #expect(try readNoteFile("keep.md", in: folder) == "# Keep\n")
            }
        }

        @Test func preparingFailsWhenTheFolderCannotBeCreated() async throws {
            try await withTemporaryRoot { home in
                try writeNoteFile("Notes", "a file", in: home)
                #expect(throws: NotesFolderSetupError.self) {
                    try NotesFolderSetup.prepareSuggestedFolder(homeDirectory: home)
                }
            }
        }

        @Test func choosingWritesAHomeRelativePathAndKeepsOtherKeys() async throws {
            try await withTemporaryRoot { home in
                let store = ConfigStore(homeDirectory: home)
                try FileManager.default.createDirectory(
                    at: store.fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data(#"{"fontSize": 15, "custom": "x"}"#.utf8).write(to: store.fileURL)
                try NotesFolderSetup.choose(
                    home.appending(path: "Documents/Notes", directoryHint: .isDirectory),
                    configStore: store,
                    homeDirectory: home
                )
                let file = try #require(try store.load())
                #expect(file.values["notesDir"] == .string("~/Documents/Notes"))
                #expect(file.values["fontSize"] == .integer(15))
                #expect(file.values["custom"] == .string("x"))
            }
        }

        @Test func choosingReturnsTheWrittenDocument() async throws {
            try await withTemporaryRoot { home in
                let store = ConfigStore(homeDirectory: home)
                let written = try NotesFolderSetup.choose(
                    home.appending(path: "Notes", directoryHint: .isDirectory),
                    configStore: store,
                    homeDirectory: home
                )
                #expect(written.serialized() == (try store.load())?.serialized())
                #expect(written.values["notesDir"] == .string("~/Notes"))
            }
        }

        @Test func choosingOutsideHomeWritesAnAbsolutePath() async throws {
            try await withTemporaryRoot { home in
                let store = ConfigStore(homeDirectory: home)
                try NotesFolderSetup.choose(
                    URL(filePath: "/Volumes/Shared/Notes", directoryHint: .isDirectory),
                    configStore: store,
                    homeDirectory: home
                )
                let file = try #require(try store.load())
                #expect(file.values["notesDir"] == .string("/Volumes/Shared/Notes"))
            }
        }

        @Test func choosingTheHomeDirectoryItselfWritesAnAbsolutePath() async throws {
            try await withTemporaryRoot { home in
                let store = ConfigStore(homeDirectory: home)
                try NotesFolderSetup.choose(home, configStore: store, homeDirectory: home)
                let file = try #require(try store.load())
                #expect(file.values["notesDir"] == .string(home.standardizedFileURL.path))
            }
        }

        @Test(arguments: ["{not json", "[1, 2]", #"{"version": 99}"#])
        func choosingFailsWithoutWritingOnAnUnusableConfig(_ content: String) async throws {
            try await withTemporaryRoot { home in
                let store = ConfigStore(homeDirectory: home)
                try FileManager.default.createDirectory(
                    at: store.fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data(content.utf8).write(to: store.fileURL)
                #expect(throws: (any Error).self) {
                    try NotesFolderSetup.choose(
                        home.appending(path: "Notes", directoryHint: .isDirectory),
                        configStore: store,
                        homeDirectory: home
                    )
                }
                #expect(try configText(store) == content)
            }
        }
    }
#endif
