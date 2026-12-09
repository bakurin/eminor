#if os(macOS)
    import EMinorCore
    import Observation

    /// The switcher's state and every decision about its keys and lifecycle.
    ///
    /// Ranking runs synchronously on the main actor, so ``openSelected()`` and ``createFromQuery()`` always act on
    /// the results of the query on screen. The view forwards each change of the session's `indexRevision` or
    /// `shownNoteRevision` to ``sessionDidChange()``.
    @MainActor
    @Observable
    public final class SwitcherModel {
        public private(set) var isPresented = false
        public private(set) var query = ""
        public private(set) var results: [NoteSummary] = []
        public private(set) var selectedPath: NotePath?
        public private(set) var message: SwitcherMessage?
        public internal(set) var tagField: TagField?
        /// Whether the list is restricted to conflict notes; cleared whenever the switcher closes.
        public private(set) var isConflictsOnly = false

        /// The title ``createFromQuery()`` would give the note, or `nil` when the query has no text words or the
        /// list is restricted to conflict notes.
        public var createTitle: String? {
            isConflictsOnly ? nil : SearchQuery(query).title
        }

        /// The key hints for the current state of the switcher.
        public var hints: [SwitcherHint] {
            let isSelectedPinned = selectedPath.flatMap { summary(at: $0) }?.isPinned == true
            return SwitcherHint.hints(
                isEditingTags: tagField != nil,
                hasResults: !results.isEmpty,
                createTitle: createTitle,
                isSelectedPinned: isSelectedPinned
            )
        }

        /// The position of the selected row in ``results``, which changes when the row moves, for example after a pin.
        public var selectedIndex: Int? {
            selectedPath.flatMap { path in results.firstIndex { $0.path == path } }
        }

        /// Whether ``trashSelected()`` has a note to move to the trash.
        public var canTrashSelected: Bool {
            isPresented && tagField == nil && selectedPath != nil
        }

        @ObservationIgnored let session: EditorSession
        @ObservationIgnored private var store: FolderStore?
        @ObservationIgnored private var ranking: SwitcherRanking?
        @ObservationIgnored private var appliedRevision = Int.min
        @ObservationIgnored private var shownNoteRevision = 0
        @ObservationIgnored var presentationGeneration = 0
        @ObservationIgnored private var isCreating = false
        @ObservationIgnored private var isTrashing = false
        @ObservationIgnored var isCommittingTags = false
        @ObservationIgnored var tagFieldGeneration = 0

        public init(session: EditorSession) {
            self.session = session
        }

        // MARK: Public API

        /// Switches to the notes of `newStore`. An open switcher is closed, because its list belongs to the old
        /// folder.
        public func setNotesStore(_ newStore: FolderStore?) {
            guard newStore !== store else {
                return
            }
            dismiss()
            store = newStore
            ranking = nil
            appliedRevision = Int.min
            results = []
            selectedPath = nil
        }

        /// Opens the switcher with an empty query, or closes it when it is open. The previous list is shown at once
        /// and the call returns after the list was updated; a folder the session does not watch is rescanned first.
        /// Does nothing without a folder.
        public func toggle() async {
            if isPresented {
                dismiss()
                return
            }
            guard store != nil else {
                return
            }
            await open()
        }

        /// Opens the switcher listing only conflict notes, or switches an open one to that list with an empty
        /// query. Refreshes like ``toggle()``. Does nothing without a folder.
        public func showConflicts() async {
            guard store != nil else {
                return
            }
            isConflictsOnly = true
            cancelTagField()
            await open()
        }

        private func open() async {
            present()
            if ranking == nil {
                await refresh()
            }
            if session.isWatching {
                // A closed switcher does not follow the index, so the list may be behind the watched changes
                if session.indexRevision != appliedRevision {
                    await refresh()
                }
                return
            }
            let generation = presentationGeneration
            await session.rescanIndex()
            guard isPresented, generation == presentationGeneration else {
                return
            }
            await refresh()
        }

        public func dismiss() {
            presentationGeneration += 1
            cancelTagField()
            isPresented = false
            isConflictsOnly = false
            message = nil
        }

        /// Ranks `text` at once and selects the first result.
        public func setQuery(_ text: String) {
            query = text
            message = nil
            results = rankedResults()
            selectedPath = firstResultPath
        }

        /// Reads the store's index again and re-ranks the current query, keeping the selection when its note is
        /// still listed.
        public func refresh() async {
            guard let store else {
                return
            }
            let revision = session.indexRevision
            let summaries = await store.summaries()
            guard store === self.store else {
                return
            }
            apply(summaries, revision: revision)
        }

        /// Closes the switcher when another note was shown and refreshes it when the index changed. Does nothing
        /// while the switcher is closed.
        public func sessionDidChange() async {
            guard isPresented else {
                return
            }
            if session.shownNoteRevision != shownNoteRevision {
                // Trashing the open note shows a new empty note behind the switcher, which must stay open for the
                // next row
                guard isTrashing else {
                    dismiss()
                    return
                }
                shownNoteRevision = session.shownNoteRevision
            }
            if session.indexRevision != appliedRevision {
                await refresh()
            }
        }

        /// Moves the selection by `offset` rows, stopping at the first and the last result.
        public func moveSelection(by offset: Int) {
            guard tagField == nil, !results.isEmpty else {
                return
            }
            let current = selectedPath.flatMap { path in results.firstIndex { $0.path == path } } ?? -1
            let target = min(max(current + offset, 0), results.count - 1)
            selectedPath = results[target].path
        }

        /// Selects the row at `path` when it is listed. Does nothing while the tag field is open.
        public func select(_ path: NotePath) {
            if tagField == nil, summary(at: path) != nil {
                selectedPath = path
            }
        }

        /// Opens the selected note and closes the switcher.
        ///
        /// - Returns: `false` when there is nothing to open or the note's file is gone; the switcher then stays open
        ///   and the list is brought up to date. A refused leave closes the switcher and returns `true`, so the
        ///   editor's banner is visible.
        public func openSelected() async -> Bool {
            guard isPresented, tagField == nil, let path = selectedPath else {
                return false
            }
            let generation = presentationGeneration
            do {
                try await session.openExisting(path)
            } catch {
                switch error {
                case .leave:
                    closeIfUnchanged(since: generation)
                    return true
                case .store, .noFolder:
                    await session.rescanIndex()
                    await refresh()
                    return false
                }
            }
            closeIfUnchanged(since: generation)
            return true
        }

        /// Creates a note titled by the query's text words and tagged by its `#tag` words, and closes the switcher.
        ///
        /// - Returns: `false` when the query has no text words or the note could not be created, in which case the
        ///   switcher stays open and a failure sets ``message``. A call while a create is in flight is ignored and
        ///   returns `true`.
        public func createFromQuery() async -> Bool {
            guard isPresented, tagField == nil else {
                return false
            }
            let parsed = SearchQuery(query)
            guard !isConflictsOnly, let title = parsed.title else {
                return false
            }
            guard !isCreating else {
                return true
            }
            isCreating = true
            defer { isCreating = false }
            let generation = presentationGeneration
            do {
                try await session.createNote(title: title, tags: parsed.tags)
            } catch {
                switch error {
                case .leave:
                    closeIfUnchanged(since: generation)
                    return true
                case .store, .noFolder:
                    if generation == presentationGeneration {
                        message = .createFailed
                    }
                    return false
                }
            }
            closeIfUnchanged(since: generation)
            return true
        }

        /// Moves the selected note to the trash and keeps the switcher open, with the row that took its place
        /// selected. The open note is saved first and replaced by a new empty note.
        ///
        /// - Returns: `false` when nothing is selected, the tag field is open or the note could not be moved; a note
        ///   whose file is gone is dropped from the list after a rescan. A call while a move is in flight is ignored
        ///   and returns `true`.
        public func trashSelected() async -> Bool {
            guard canTrashSelected, let path = selectedPath else {
                return false
            }
            guard !isTrashing else {
                return true
            }
            isTrashing = true
            defer { isTrashing = false }
            let generation = presentationGeneration
            let didTrash = await session.trash(path)
            guard generation == presentationGeneration else {
                return didTrash
            }
            shownNoteRevision = session.shownNoteRevision
            if !didTrash {
                await session.rescanIndex()
            }
            await refresh()
            return didTrash
        }

        /// Closes the tag field, or else the switcher.
        ///
        /// - Returns: `false` when neither was open, so the caller hides the panel instead.
        public func handleEscape() -> Bool {
            if tagField != nil {
                cancelTagField()
                return true
            }
            guard isPresented else {
                return false
            }
            dismiss()
            return true
        }

        // MARK: Internal

        /// Replaces the ranked list with `summaries` read at `revision`; a list older than the last applied one is
        /// dropped, so refreshes that interleave cannot bring back an older index.
        func apply(_ summaries: [NoteSummary], revision: Int) {
            guard revision >= appliedRevision else {
                return
            }
            appliedRevision = revision
            let selectedIndex = selectedPath.flatMap { path in results.firstIndex { $0.path == path } }
            ranking = SwitcherRanking(summaries)
            results = rankedResults()
            if let field = tagField, summary(at: field.path) == nil {
                cancelTagField()
            }
            if let selectedPath, summary(at: selectedPath) != nil {
                return
            }
            // A selected note that left the list hands the selection to the row now in its place, so trashing
            // several notes in a row needs no arrow keys
            guard let selectedIndex, !results.isEmpty else {
                selectedPath = firstResultPath
                return
            }
            selectedPath = results[min(selectedIndex, results.count - 1)].path
        }

        // MARK: Private helpers

        private func present() {
            presentationGeneration += 1
            isPresented = true
            message = nil
            query = ""
            shownNoteRevision = session.shownNoteRevision
            results = rankedResults()
            selectedPath = firstResultPath
        }

        private var firstResultPath: NotePath? {
            results.first?.path
        }

        func summary(at path: NotePath) -> NoteSummary? {
            results.first { $0.path == path }
        }

        private func rankedResults() -> [NoteSummary] {
            let ranked = ranking?.rank(SearchQuery(query)) ?? []
            return isConflictsOnly ? ranked.filter(\.isConflictNote) : ranked
        }

        func cancelTagField() {
            tagFieldGeneration += 1
            tagField = nil
        }

        private func closeIfUnchanged(since generation: Int) {
            if generation == presentationGeneration {
                dismiss()
            }
        }
    }
#endif
