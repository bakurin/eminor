#if os(macOS)
    import EMinorCore
    import Observation

    /// The state of the note info overlay: what it shows about the open note and whether it is open.
    ///
    /// While the overlay is open the panel forwards each change of the session's `indexRevision`,
    /// `shownNoteRevision`, `content` and `banner` to ``sessionDidChange()``. While it is closed the model reads
    /// nothing.
    @MainActor
    @Observable
    public final class NoteInfoModel {
        public enum Content: Equatable, Sendable {
            /// A new note whose file does not exist yet.
            case notSaved
            /// The file is gone; the text is kept in the editor.
            case deletedElsewhere
            /// The file's details cannot be read; `title` comes from the editor.
            case unavailable(title: String)
            case note(NoteSummary, statuses: [NoteInfoStatus])
        }

        public private(set) var isPresented = false
        public private(set) var content: Content?
        /// Whether ``present()`` is still reading the details; the overlay is not open yet.
        public private(set) var isOpening = false

        @ObservationIgnored private let session: EditorSession
        @ObservationIgnored private var shownNoteRevision = 0
        @ObservationIgnored private var generation = 0

        public init(session: EditorSession) {
            self.session = session
        }

        // MARK: Public API

        /// Opens the note info once the open note's details are read, so it never shows the previous note's
        /// content. Does nothing when it is open or opening, when the editor shows no note, or when another note
        /// is shown while the details are read.
        public func present() async {
            guard !isPresented, !isOpening else {
                return
            }
            generation += 1
            let current = generation
            let revision = session.shownNoteRevision
            isOpening = true
            let details = await session.shownNoteDetails()
            guard current == generation else {
                return
            }
            isOpening = false
            guard revision == session.shownNoteRevision, let mapped = Self.content(for: details) else {
                return
            }
            shownNoteRevision = revision
            content = mapped
            isPresented = true
        }

        public func dismiss() {
            generation += 1
            isOpening = false
            isPresented = false
            content = nil
        }

        /// Reads the open note's details again. The result of a refresh that a newer one or a dismissal overtook is
        /// dropped. Closes the note info when the editor no longer shows a note. Does nothing while it is closed.
        public func refresh() async {
            guard isPresented else {
                return
            }
            generation += 1
            let current = generation
            let details = await session.shownNoteDetails()
            guard current == generation else {
                return
            }
            if let mapped = Self.content(for: details) {
                content = mapped
            } else {
                dismiss()
            }
        }

        /// Closes the note info when another note was shown and refreshes it on any other change. Does nothing
        /// while it is closed.
        public func sessionDidChange() async {
            guard isPresented else {
                return
            }
            if session.shownNoteRevision != shownNoteRevision {
                dismiss()
            } else {
                await refresh()
            }
        }

        // MARK: Private helpers

        private static func content(for details: EditorSession.ShownNoteDetails) -> Content? {
            switch details {
            case .noNote:
                nil
            case .noFile:
                .notSaved
            case .deletedElsewhere:
                .deletedElsewhere
            case .unavailable(let title):
                .unavailable(title: title)
            case .summary(let summary, let isDirty, let banner):
                .note(summary, statuses: statuses(for: summary, isDirty: isDirty, banner: banner))
            }
        }

        private static func statuses(
            for summary: NoteSummary,
            isDirty: Bool,
            banner: EditorSession.Banner?
        ) -> [NoteInfoStatus] {
            var statuses: [NoteInfoStatus] = []
            if summary.isConflictNote {
                statuses.append(.conflictNote)
            }
            if summary.isFrontmatterInvalid {
                statuses.append(.frontmatterInvalid)
            }
            let hasFailedSave = banner == .saveFailed || banner == .leaveRefused
            if isDirty && !hasFailedSave {
                statuses.append(.unsavedChanges)
            }
            if hasFailedSave {
                statuses.append(.saveFailed)
            }
            if case .conflictSaved(let path) = banner {
                statuses.append(.conflictSaved(path))
            }
            return statuses
        }
    }
#endif
