#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct NoteExporterTests {
        private static let texts = ["a\r\nb\r\n", "e\u{301} caf\u{E9}", "party \u{1F389}\u{1F469}\u{200D}\u{1F4BB}"]

        @Test(arguments: texts)
        func writtenBytesEqualTheGivenData(text: String) async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "out.md")
                try await NoteExporter().write(Data(text.utf8), to: destination, notesRoot: nil)
                let written = try Data(contentsOf: destination)
                #expect(written == Data(text.utf8))
                expectSameBytes(String(decoding: written, as: UTF8.self), text)
            }
        }

        @Test
        func existingFileOutsideTheNotesFolderIsReplaced() async throws {
            try await withTemporaryRoot { root in
                let notes = root.appending(path: "notes", directoryHint: .isDirectory)
                let exports = root.appending(path: "exports", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
                let destination = exports.appending(path: "out.md")
                try Data("old".utf8).write(to: destination)
                try await NoteExporter().write(Data("new".utf8), to: destination, notesRoot: notes)
                #expect(try Data(contentsOf: destination) == Data("new".utf8))
            }
        }

        @Test
        func destinationInsideTheNotesFolderIsRefusedAndNothingIsWritten() async throws {
            try await withTemporaryRoot { root in
                let sub = root.appending(path: "sub", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
                let existing = root.appending(path: "keep.md")
                try Data("keep".utf8).write(to: existing)
                for destination in [root.appending(path: "out.md"), sub.appending(path: "out.md"), existing] {
                    await #expect(throws: NoteExportError.insideNotesFolder) {
                        try await NoteExporter().write(Data("x".utf8), to: destination, notesRoot: root)
                    }
                }
                #expect(!FileManager.default.fileExists(atPath: root.appending(path: "out.md").path))
                #expect(!FileManager.default.fileExists(atPath: sub.appending(path: "out.md").path))
                #expect(try Data(contentsOf: existing) == Data("keep".utf8))
            }
        }

        @Test
        func destinationReachedThroughASymlinkIntoTheNotesFolderIsRefused() async throws {
            try await withTemporaryRoot { parent in
                let notes = parent.appending(path: "notes", directoryHint: .isDirectory)
                let link = parent.appending(path: "exports", directoryHint: .notDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: notes)
                await #expect(throws: NoteExportError.insideNotesFolder) {
                    try await NoteExporter().write(Data("x".utf8), to: link.appending(path: "out.md"), notesRoot: notes)
                }
                #expect(try FileManager.default.contentsOfDirectory(atPath: notes.path).isEmpty)
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func failedReplacementLeavesTheExistingFileUntouched() async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "out.md")
                try Data("old".utf8).write(to: destination)
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                await #expect(throws: NoteExportError.noPermission) {
                    try await NoteExporter().write(Data("new".utf8), to: destination, notesRoot: nil)
                }
                #expect(try Data(contentsOf: destination) == Data("old".utf8))
                #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["out.md"])
            }
        }

        @Test
        func nilNotesRootNeverRefuses() async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "out.md")
                try await NoteExporter().write(Data("x".utf8), to: destination, notesRoot: nil)
                #expect(FileManager.default.fileExists(atPath: destination.path))
            }
        }

        @Test(.enabled(if: getuid() != 0))
        func readOnlyDirectoryThrowsNoPermissionAndLeavesNoFile() async throws {
            try await withTemporaryRoot { root in
                try makeReadOnly(root)
                defer { restorePermissions(root) }
                await #expect(throws: NoteExportError.noPermission) {
                    try await NoteExporter().write(Data("x".utf8), to: root.appending(path: "out.md"), notesRoot: nil)
                }
                #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
            }
        }

        @Test
        func missingDirectoryThrowsFailed() async throws {
            try await withTemporaryRoot { root in
                let destination = root.appending(path: "missing/out.md")
                await #expect(throws: NoteExportError.failed) {
                    try await NoteExporter().write(Data("x".utf8), to: destination, notesRoot: nil)
                }
            }
        }

        @Test
        func moveFileWritesTheBytesAndRemovesTheSource() async throws {
            try await withTemporaryRoot { root in
                let source = root.appending(path: "temp.pdf")
                let destination = root.appending(path: "out.pdf")
                let bytes = Data([0x25, 0x50, 0x44, 0x46, 0x00, 0xFF])
                try bytes.write(to: source)
                try await NoteExporter().moveFile(at: source, to: destination, notesRoot: nil)
                #expect(try Data(contentsOf: destination) == bytes)
                #expect(!FileManager.default.fileExists(atPath: source.path))
            }
        }

        @Test
        func moveFileInsideTheNotesFolderThrowsAndStillRemovesTheSource() async throws {
            try await withTemporaryRoot { root in
                let notes = root.appending(path: "notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                let source = root.appending(path: "temp.pdf")
                try Data("x".utf8).write(to: source)
                await #expect(throws: NoteExportError.insideNotesFolder) {
                    try await NoteExporter().moveFile(
                        at: source,
                        to: notes.appending(path: "out.pdf"),
                        notesRoot: notes
                    )
                }
                #expect(!FileManager.default.fileExists(atPath: source.path))
                #expect(!FileManager.default.fileExists(atPath: notes.appending(path: "out.pdf").path))
            }
        }

        @Test
        func moveFileRemovesTheSourceWhenTheWriteFails() async throws {
            try await withTemporaryRoot { root in
                let source = root.appending(path: "temp.pdf")
                try Data("x".utf8).write(to: source)
                await #expect(throws: NoteExportError.failed) {
                    try await NoteExporter().moveFile(
                        at: source,
                        to: root.appending(path: "missing/out.pdf"),
                        notesRoot: nil
                    )
                }
                #expect(!FileManager.default.fileExists(atPath: source.path))
            }
        }

        @Test
        func moveFileOfMissingSourceThrowsFailed() async throws {
            _ = try await withTemporaryRoot { root in
                await #expect(throws: NoteExportError.failed) {
                    try await NoteExporter().moveFile(
                        at: root.appending(path: "none.pdf"),
                        to: root.appending(path: "out.pdf"),
                        notesRoot: nil
                    )
                }
            }
        }
    }

    struct NoteExportErrorTests {
        @Test(arguments: [
            (code: CocoaError.Code.fileWriteNoPermission, expected: NoteExportError.noPermission),
            (code: .fileWriteVolumeReadOnly, expected: .noPermission),
            (code: .fileWriteOutOfSpace, expected: .noSpace),
            (code: .fileNoSuchFile, expected: .failed),
        ])
        func cocoaErrorCodesMapToCases(code: CocoaError.Code, expected: NoteExportError) {
            #expect(NoteExportError(CocoaError(code)) == expected)
        }

        @Test
        func unrelatedErrorMapsToFailed() {
            struct Unrelated: Error {}
            #expect(NoteExportError(Unrelated()) == .failed)
        }

        @Test(arguments: [
            (code: POSIXErrorCode.EACCES, expected: NoteExportError.noPermission),
            (code: .EPERM, expected: .noPermission),
            (code: .EROFS, expected: .noPermission),
            (code: .ENOSPC, expected: .noSpace),
            (code: .EDQUOT, expected: .noSpace),
            (code: .EIO, expected: .failed),
        ])
        func posixErrorsMapToCases(code: POSIXErrorCode, expected: NoteExportError) {
            #expect(NoteExportError(NSError(domain: NSPOSIXErrorDomain, code: Int(code.rawValue))) == expected)
        }
    }
#endif
