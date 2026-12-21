#if os(macOS)
    import EMinorCore

    /// Owns the switcher and the note info and keeps at most one of them open.
    ///
    /// The panel goes through this type for every overlay open, close and `Esc`, so the two never show together.
    @MainActor
    public final class PanelOverlays {
        public let switcher: SwitcherModel
        public let noteInfo: NoteInfoModel

        /// Whether the switcher or the note info is open.
        public var isAnyPresented: Bool {
            switcher.isPresented || noteInfo.isPresented
        }

        private let session: EditorSession

        public init(session: EditorSession, switcher: SwitcherModel, noteInfo: NoteInfoModel) {
            self.session = session
            self.switcher = switcher
            self.noteInfo = noteInfo
        }

        // MARK: Public API

        /// Opens the switcher, or closes it when it is open. An open note info is closed first.
        public func toggleSwitcher() async {
            noteInfo.dismiss()
            await switcher.toggle()
        }

        /// Opens the switcher when it is closed; an open switcher stays as it is, with its query, selection and
        /// mode. An open note info is closed first. Does nothing without a folder.
        public func showSwitcher() async {
            noteInfo.dismiss()
            guard !switcher.isPresented else {
                return
            }
            await switcher.toggle()
        }

        /// Opens the switcher listing only conflict notes, or switches an open switcher to that list. An open note
        /// info is closed first.
        public func showConflicts() async {
            noteInfo.dismiss()
            await switcher.showConflicts()
        }

        /// Opens the note info, or closes it when it is open. An open switcher is closed first, and its
        /// uncommitted tags are discarded. A second toggle while the first is still opening it cancels the opening.
        /// Does nothing when the editor shows no note.
        public func toggleNoteInfo() async {
            if noteInfo.isPresented || noteInfo.isOpening {
                noteInfo.dismiss()
                return
            }
            guard case .note = session.content else {
                return
            }
            switcher.dismiss()
            await noteInfo.present()
        }

        /// Closes any open overlay, then switches the shown note between Visual and Markdown. Does nothing, and
        /// leaves the overlays open, when the editor shows no note.
        public func toggleMarkdownMode() {
            guard case .note = session.content else {
                return
            }
            dismissAll()
            session.toggleMode()
        }

        /// Shows the previous note in the history and closes any open overlay once a note is shown.
        ///
        /// When nothing opens, because the history is empty, only holds notes that are gone, or the open note could
        /// not be saved, the overlays stay as they are.
        public func goBack() async -> HistoryMove {
            await move(.back)
        }

        /// Shows the next note in the history and closes any open overlay once a note is shown, as ``goBack()`` does.
        public func goForward() async -> HistoryMove {
            await move(.forward)
        }

        /// Moves through the history in `direction`, as ``goBack()`` and ``goForward()`` do.
        public func move(_ direction: NoteHistory.Direction) async -> HistoryMove {
            let availability = session.historyAvailability
            switch direction {
            case .back where !availability.canGoBack, .forward where !availability.canGoForward:
                return .nothingToOpen
            case .back, .forward:
                break
            }
            let result = await session.move(direction)
            return dismissingOverlays(afterOpening: result)
        }

        /// Whether Move to Trash has a note to act on: the switcher's selection while the switcher is open, otherwise
        /// the note in the editor.
        public var canTrash: Bool {
            switcher.isPresented ? switcher.canTrashSelected : session.canTrashCurrent
        }

        /// The note Show in Finder acts on: the switcher's selection while the switcher is open and its tag field is
        /// closed, otherwise the note in the editor while it has a file, or the note the editor's placeholder shows.
        /// `nil` when there is no such note.
        public var revealablePath: NotePath? {
            if switcher.isPresented {
                return switcher.tagField == nil ? switcher.selectedPath : nil
            }
            switch session.content {
            case .tooLarge(let path), .unreadable(let path), .downloading(let path):
                return path
            case .note:
                return session.shownNotePath
            case .loading, .noFolder:
                return nil
            }
        }

        /// Moves the switcher's selected note to the trash while the switcher is open, otherwise the note in the
        /// editor. Does nothing while the switcher's tag field is open, like the switcher's other keys.
        ///
        /// - Returns: `false` when the switcher is open and its selected note could not be moved, so the caller can
        ///   signal it; the editor reports its own failures.
        public func moveToTrash() async -> Bool {
            guard switcher.isPresented else {
                await session.trashCurrent()
                return true
            }
            if switcher.tagField != nil {
                return true
            }
            return await switcher.trashSelected()
        }

        private func dismissingOverlays(afterOpening move: HistoryMove) -> HistoryMove {
            if move == .opened {
                dismissAll()
            }
            return move
        }

        /// Whether Pin has a note to act on: the switcher's selection while the switcher is open, otherwise the note
        /// in the editor. `false` while the switcher's tag field is open.
        public var canTogglePin: Bool {
            switcher.isPresented ? switcher.canPinSelected : session.canPinCurrent
        }

        /// Whether the note ``togglePin()`` would act on is pinned.
        public var isTargetPinned: Bool {
            guard switcher.isPresented else {
                return session.isCurrentPinned
            }
            guard let path = switcher.selectedPath else {
                return false
            }
            return switcher.summary(at: path)?.isPinned == true
        }

        /// Pins the switcher's selected note while the switcher is open, otherwise the note in the editor, or
        /// unpins it when it is pinned. Does nothing while the switcher's tag field is open, like the switcher's
        /// other keys.
        ///
        /// - Returns: `false` when the target cannot be pinned or the write failed, so the caller can signal it.
        public func togglePin() async -> Bool {
            if switcher.isPresented {
                return await switcher.togglePinSelected()
            }
            guard session.canPinCurrent, let path = session.shownNotePath else {
                return false
            }
            do {
                try await session.setPinned(!session.isCurrentPinned, of: path)
            } catch {
                return false
            }
            return true
        }

        public func dismissAll() {
            switcher.dismiss()
            noteInfo.dismiss()
        }

        /// Closes the tag field, else the switcher, else the note info.
        ///
        /// - Returns: `false` when nothing was open, so the caller hides the panel instead.
        public func handleEscape() -> Bool {
            if switcher.handleEscape() {
                return true
            }
            guard noteInfo.isPresented else {
                return false
            }
            noteInfo.dismiss()
            return true
        }
    }
#endif
