import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderScannerTests {
    // MARK: Skip rules

    @Test func findsNotesAtEveryDepth() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", "text", in: root)
            try writeNoteFile("work/acme.md", "text", in: root)
            try writeNoteFile("work/clients/big corp.md", "text", in: root)

            #expect(
                try FolderScanner(root: root).scan() == paths("inbox.md", "work/acme.md", "work/clients/big corp.md")
            )
        }
    }

    @Test(arguments: ["Notes.MD", "plan.Md", "todo.mD"])
    func findsNotesWithAnyCaseOfTheExtension(filename: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(filename, "text", in: root)

            #expect(try FolderScanner(root: root).scan() == paths(filename))
        }
    }

    @Test(arguments: [".git", ".obsidian", ".trash"])
    func doesNotDescendIntoDotDirectories(folder: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("\(folder)/hidden.md", "text", in: root)
            try writeNoteFile("\(folder)/nested/deeper.md", "text", in: root)
            try writeNoteFile("work/\(folder)/hidden.md", "text", in: root)
            try writeNoteFile("visible.md", "text", in: root)

            #expect(try FolderScanner(root: root).scan() == paths("visible.md"))
        }
    }

    @Test(arguments: [".hidden.md", ".eminor-x.tmp", ".md", "notes.txt", "notes.md.txt", "notes", "README"])
    func skipsFilesThatAreNotNotes(filename: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(filename, "text", in: root)
            try writeNoteFile("work/\(filename)", "text", in: root)
            try writeNoteFile("visible.md", "text", in: root)

            #expect(try FolderScanner(root: root).scan() == paths("visible.md"))
        }
    }

    @Test func descendsIntoAFolderNamedLikeANote() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("archive.md/old.md", "text", in: root)

            #expect(try FolderScanner(root: root).scan() == paths("archive.md/old.md"))
        }
    }

    @Test func skipsSymbolicLinks() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("real/acme.md", "text", in: root)
            try writeNoteFile("target.md", "text", in: root)
            try createLink("link.md", to: root.appending(component: "target.md"), in: root)
            try createLink("linked folder", to: root.appending(component: "real"), in: root)
            try createLink("real/loop", to: root, in: root)
            try createLink("dangling.md", to: root.appending(component: "missing.md"), in: root)

            #expect(try FolderScanner(root: root).scan() == paths("real/acme.md", "target.md"))
        }
    }

    @Test func anEmptyRootHasNoNotes() async throws {
        try await withTemporaryRoot { root in
            try FileManager.default.createDirectory(
                at: root.appending(component: "empty"),
                withIntermediateDirectories: true
            )

            #expect(try FolderScanner(root: root).scan().isEmpty)
        }
    }

    // MARK: Temporary files

    @Test func findsTemporaryFilesInTheRootAndInSubfolders() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(".eminor-x.tmp", "text", in: root)
            try writeNoteFile("work/clients/.eminor-y.tmp", "text", in: root)
            try writeNoteFile("inbox.md", "text", in: root)

            #expect(
                try FolderScanner(root: root).temporaryFiles() == [
                    root.appending(component: ".eminor-x.tmp", directoryHint: .notDirectory),
                    root.appending(path: "work/clients/.eminor-y.tmp", directoryHint: .notDirectory),
                ]
            )
        }
    }

    @Test(arguments: [".git", ".trash"])
    func doesNotListTemporaryFilesInDotDirectories(folder: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("\(folder)/.eminor-x.tmp", "text", in: root)
            try writeNoteFile("work/\(folder)/.eminor-y.tmp", "text", in: root)

            #expect(try FolderScanner(root: root).temporaryFiles().isEmpty)
        }
    }

    @Test(arguments: [".eminor-x.md", "eminor-x.tmp", ".eminor-x.tmp.md", ".Eminor-x.tmp", ".eminor-x.TMP"])
    func doesNotListFilesNamedUnlikeTemporaryFiles(filename: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(filename, "text", in: root)

            #expect(try FolderScanner(root: root).temporaryFiles().isEmpty)
        }
    }

    @Test func doesNotListASymbolicLinkNamedLikeATemporaryFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("target.md", "text", in: root)
            try createLink(".eminor-x.tmp", to: root.appending(component: "target.md"), in: root)

            #expect(try FolderScanner(root: root).temporaryFiles().isEmpty)
        }
    }

    @Test func doesNotListAFolderNamedLikeATemporaryFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(".eminor-x.tmp/inner.md", "text", in: root)

            #expect(try FolderScanner(root: root).temporaryFiles().isEmpty)
        }
    }

    // MARK: Errors

    @Test func aMissingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let missing = root.appending(component: "missing")

            #expect {
                try FolderScanner(root: missing).scan()
            } throws: { error in
                isIOError(error)
            }
        }
    }

    // Leaving out the notes of a folder that cannot be listed would look like they were deleted. The superuser can
    // list any folder
    @Test(.enabled(if: getuid() != 0))
    func aFolderThatCannotBeListedIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", "text", in: root)
            try writeNoteFile("private/acme.md", "text", in: root)
            let folder = root.appending(component: "private")
            try setPermissions(0o000, of: folder)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o755, of: folder)
            }

            #expect(throws: StoreError.io(folder, reason: "list folder")) {
                try FolderScanner(root: root).scan()
            }
        }
    }

    @Test func temporaryFilesOfAMissingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let missing = root.appending(component: "missing")

            #expect {
                try FolderScanner(root: missing).temporaryFiles()
            } throws: { error in
                isIOError(error)
            }
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func temporaryFilesOfAFolderThatCannotBeListedIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("private/acme.md", "text", in: root)
            let folder = root.appending(component: "private")
            try setPermissions(0o000, of: folder)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o755, of: folder)
            }

            #expect(throws: StoreError.io(folder, reason: "list folder")) {
                try FolderScanner(root: root).temporaryFiles()
            }
        }
    }

    @Test func aRootThatIsAFileIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("file.md", "text", in: root)

            #expect {
                try FolderScanner(root: root.appending(component: "file.md")).scan()
            } throws: { error in
                isIOError(error)
            }
        }
    }

    // MARK: Cancellation

    @Test func aCancelledTaskStopsTheScan() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", "text", in: root)
            let scanner = FolderScanner(root: root)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try scanner.scan()
            }

            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }
    }

    // MARK: Helpers

    private func createLink(_ relativePath: String, to destination: URL, in root: URL) throws {
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: relativePath, directoryHint: .notDirectory),
            withDestinationURL: destination
        )
    }

    private func isIOError(_ error: any Error) -> Bool {
        guard case .io = error as? StoreError else {
            return false
        }
        return true
    }
}
