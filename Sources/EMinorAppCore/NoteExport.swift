#if os(macOS)
    import EMinorCore
    import Foundation

    /// Rules for exporting the open note out of the app.
    public enum NoteExport {
        /// Whether `text` has anything to export: false for text made only of whitespace.
        public static func isExportable(_ text: String) -> Bool {
            !text.allSatisfy(\.isWhitespace)
        }

        /// The file name the save sheet suggests, `fileExtension` included.
        ///
        /// An existing note keeps its file name stem. A note without a file uses the slug of the title line of
        /// `text`, or `createdAt` in `timeZone` when there is no usable title.
        public static func suggestedFileName(
            notePath: NotePath?,
            text: String,
            fileExtension: String,
            createdAt: Date,
            timeZone: TimeZone
        ) -> String {
            let stem =
                notePath?.filenameStem
                ?? Slug.make(title: NoteDocument.title(ofBody: text) ?? "", createdAt: createdAt, timeZone: timeZone)
            return "\(stem).\(fileExtension)"
        }

        /// Whether `url` is `notesRoot` or lies below it.
        ///
        /// Neither has to exist. Symbolic links are resolved on the deepest existing ancestor, and names are
        /// compared as the file system does, ignoring case and normalisation, so a spelling that only differs
        /// that way counts as inside.
        public static func isInsideNotesFolder(_ url: URL, notesRoot: URL) -> Bool {
            let rootComponents = resolvedComponents(of: notesRoot)
            let components = resolvedComponents(of: url)
            guard components.count >= rootComponents.count else {
                return false
            }
            return zip(rootComponents, components).allSatisfy { rootName, name in
                Array(Slug.collisionKey(rootName).utf8) == Array(Slug.collisionKey(name).utf8)
            }
        }

        /// The folder the save sheet should start in, or `nil` to leave the sheet's own choice.
        ///
        /// The sheet remembers its last folder. When that is inside the notes folder, `documents` replaces it, unless
        /// `documents` is inside the notes folder too; the sheet's own choice then stays and its validation refuses
        /// the notes folder.
        public static func startingFolder(remembered: URL?, notesRoot: URL?, documents: URL) -> URL? {
            guard let remembered, let notesRoot, isInsideNotesFolder(remembered, notesRoot: notesRoot),
                !isInsideNotesFolder(documents, notesRoot: notesRoot)
            else {
                return nil
            }
            return documents
        }

        private static func resolvedComponents(of url: URL) -> [String] {
            let fileManager = FileManager.default
            var existing = url.standardizedFileURL
            var remaining: [String] = []
            while !fileManager.fileExists(atPath: existing.path(percentEncoded: false)) {
                let parent = existing.deletingLastPathComponent()
                guard parent.path(percentEncoded: false) != existing.path(percentEncoded: false) else {
                    break
                }
                remaining.insert(existing.lastPathComponent, at: 0)
                existing = parent
            }
            let resolved = existing.resolvingSymlinksInPath()
            return (resolved.pathComponents + remaining).filter { $0 != "/" }
        }
    }
#endif
