#if os(macOS)
    import EMinorCore
    import Foundation

    /// Renders and writes exports of the open note on a thread of its own, away from the main actor.
    public actor NoteExporter {
        private let executor = ThreadExecutor(name: "EMinor.NoteExporter")

        public nonisolated var unownedExecutor: UnownedSerialExecutor {
            executor.asUnownedSerialExecutor()
        }

        public init() {}

        /// Renders `text` as a rendered note, with the markdown markers resolved.
        public func render(_ text: String) -> PreviewDocument {
            PreviewRenderer().render(text)
        }

        /// Writes `data` to `url`, replacing a file the user confirmed replacing.
        ///
        /// Nothing is written when `url` is inside `notesRoot`. A partially written file never appears under `url`.
        /// A symbolic link at `url` is replaced by the file, not written through.
        /// - Throws: ``NoteExportError``
        public func write(_ data: Data, to url: URL, notesRoot: URL?) throws(NoteExportError) {
            try Self.writeData(data, to: url, notesRoot: notesRoot)
        }

        /// Moves the file at `source` to `url` with the same rules as ``write(_:to:notesRoot:)``.
        ///
        /// `source` is removed whether or not the move succeeds, because it is a temporary file.
        /// - Throws: ``NoteExportError``
        public func moveFile(at source: URL, to url: URL, notesRoot: URL?) throws(NoteExportError) {
            defer {
                // A leftover temporary file is harmless, and the caller can do nothing about it
                try? FileManager.default.removeItem(at: source)
            }
            let data: Data
            do {
                data = try Data(contentsOf: source)
            } catch {
                throw NoteExportError(error)
            }
            try Self.writeData(data, to: url, notesRoot: notesRoot)
        }

        private static func writeData(_ data: Data, to url: URL, notesRoot: URL?) throws(NoteExportError) {
            if let notesRoot, NoteExport.isInsideNotesFolder(url, notesRoot: notesRoot) {
                throw .insideNotesFolder
            }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                throw NoteExportError(error)
            }
        }
    }
#endif
