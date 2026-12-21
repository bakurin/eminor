#if os(macOS)
    import EMinorCore
    import Foundation
    import Observation

    /// The open note, its text and the save pipeline behind the editor.
    ///
    /// Every operation that changes which note is open, or writes it, runs on one serial chain, so two of them never
    /// overlap. Edits update the text at once; the view passes the `reloadRevision` it last applied, and an edit made
    /// against an older revision is dropped, so a keystroke made against a previous note never reaches the next one.
    @MainActor
    @Observable
    public final class EditorSession {
        public enum Content: Equatable, Sendable {
            /// Before the first notes folder is set.
            case loading
            case noFolder
            case note(text: String, isDirty: Bool)
            case tooLarge(NotePath)
            case unreadable(NotePath)
            /// The note's content is not on this device yet; it opens by itself once it has arrived.
            case downloading(NotePath)
        }

        /// What the panel's title bar names.
        public enum PanelTitle: Equatable, Sendable {
            /// Nothing to name: no folder is set yet or none is usable.
            case empty
            /// A note without a file and without a title line; the view supplies the words for it.
            case newNote
            /// A title line of the note or, without one, the stem of its filename.
            case text(String)
        }

        /// A condition the view shows next to the text.
        public enum Banner: Equatable, Sendable {
            /// A write failed; the next edit and leaving the note retry it.
            case saveFailed
            /// The file changed elsewhere; its version was kept in the named conflict note.
            case conflictSaved(NotePath)
            /// The file is gone and no note with the same `id` exists; the text is kept in the editor.
            case deletedElsewhere
            /// The text could not be written, so the editor stayed on the note.
            case leaveRefused
        }

        private enum SaveOutcome {
            case saved
            // A conflict note was written but the file changed again before the text could be saved
            case raced
            case failed
        }

        private struct OpenNote {
            // `nil` until the note's file exists
            var loaded: LoadedNote?
            var isCreatedInSession: Bool
            var text: String
            var editVersion = 0
            var savedVersion = 0
            var isDeletedElsewhere = false

            var isDirty: Bool {
                editVersion != savedVersion
            }

            var hasFile: Bool {
                loaded != nil && !isDeletedElsewhere
            }

            var hasText: Bool {
                !text.allSatisfy(\.isWhitespace)
            }

            static var empty: OpenNote {
                OpenNote(loaded: nil, isCreatedInSession: true, text: "")
            }
        }

        private enum Target {
            case note(OpenNote)
            case placeholder(Content)
        }

        private static let autosaveDelay = Duration.milliseconds(500)
        private static let maximumRaceRetries = 3
        private static let downloadCheckInterval = Duration.seconds(2)

        public private(set) var content = Content.loading
        public private(set) var reloadRevision = 0
        public internal(set) var indexRevision = 0
        /// Bumped whenever a note other than the one already shown is displayed, so an overlay can tell that the
        /// user's context changed.
        public private(set) var shownNoteRevision = 0
        public internal(set) var banner: Banner?
        /// Whether going back or forward has a note to go to.
        public private(set) var historyAvailability = HistoryAvailability(canGoBack: false, canGoForward: false)
        /// The mode the shown note is in. Edit while no note is shown.
        public private(set) var mode = NoteOpenMode.markdown
        /// The mode an existing note with text opens in; a change leaves the shown note's mode alone.
        @ObservationIgnored public var openNotesIn = NoteOpenMode.visual
        /// Whether index changes of the current folder arrive through a watcher. While `false`, the index only
        /// changes when something rescans it.
        public private(set) var isWatching = false
        /// Called when applying watched folder changes fails; once per run of failures, so an unreadable folder does
        /// not repeat it on every event.
        @ObservationIgnored public var onWatchFailure: (@MainActor (any Error) -> Void)?
        /// Called when keeping a note's iCloud conflict versions fails; once per run of failures, so a version that
        /// keeps failing is not reported again on every event.
        @ObservationIgnored public var onConflictVersionFailure: (@MainActor (any Error) -> Void)?
        /// Called synchronously, with the new `reloadRevision`, whenever the view must replace its text: a note opened,
        /// switched to or reloaded.
        @ObservationIgnored public var onReload: (@MainActor (NoteReload) -> Void)?
        /// Called synchronously when the shown note's mode changes without new text, so the view keeps its text and
        /// undo history. A mode that arrives with new text is in `NoteReload` instead.
        @ObservationIgnored public var onModeChange: (@MainActor (NoteOpenMode) -> Void)?
        /// Called synchronously after every successful write of the open note's text: a save, the creation of a new
        /// note's file, or a deleted note written as a new file. Also called when the write is part of leaving the
        /// note. Not called for tag writes of other notes or when only a conflict copy was written.
        @ObservationIgnored public var onNoteSaved: (@MainActor () -> Void)?
        /// Where the user is in the shown note; asked before the note is replaced.
        @ObservationIgnored public var currentPosition: (@MainActor () -> NotePosition?)?

        @ObservationIgnored private let scheduler: AutosaveScheduler
        @ObservationIgnored private let uiState: any UIStateStoring
        @ObservationIgnored private let maximumNoteSize: Int
        @ObservationIgnored var store: FolderStore?
        @ObservationIgnored private var rescan: (store: FolderStore, task: Task<Void, Never>)?
        @ObservationIgnored private var watchTask: Task<Void, Never>?
        @ObservationIgnored private var watchGeneration = 0
        @ObservationIgnored private var hasReportedApplyFailure = false
        @ObservationIgnored var hasReportedConflictVersionFailure = false
        // Notes with versions that are not local yet or could not be written; looked up again on the next batch
        @ObservationIgnored var pendingConflictVersionPaths: Set<NotePath> = []
        @ObservationIgnored var conflictSweep: Task<Void, Never>?
        // Notes asked to download since the folder was set; a note is asked for once per folder
        @ObservationIgnored var requestedDownloads: Set<NotePath> = []
        @ObservationIgnored var downloadRequests: Task<Void, Never>?
        // Downloads of opened notes that are still being requested or read; dropped when the folder changes
        @ObservationIgnored var openedNoteDownloads: [NotePath: Task<Void, Never>] = [:]
        @ObservationIgnored private var downloadTick: AutosaveScheduler.Pending?
        @ObservationIgnored private var downloadTickGeneration = 0
        @ObservationIgnored private var folderKey: String?
        private var note: OpenNote?
        @ObservationIgnored private(set) var history = NoteHistory() {
            didSet {
                if history.availability != historyAvailability {
                    historyAvailability = history.availability
                }
            }
        }
        @ObservationIgnored private var pendingAutosave: AutosaveScheduler.Pending?
        @ObservationIgnored private var autosaveGeneration = 0
        @ObservationIgnored private var chainTail: Task<Void, Never>?
        @ObservationIgnored private var chainVersion = 0
        @ObservationIgnored private var rememberedValue: String?

        public init(
            clock: any Clock<Duration>,
            uiState: some UIStateStoring,
            maximumNoteSize: Int = 1_048_576
        ) {
            scheduler = AutosaveScheduler(clock: clock)
            self.uiState = uiState
            self.maximumNoteSize = maximumNoteSize
        }

        /// The title of the shown note, following unsaved edits. Reading it tracks the shown note, so a switch between
        /// notes with equal text is observed as well.
        public var panelTitle: PanelTitle {
            switch content {
            case .loading, .noFolder:
                return .empty
            case .tooLarge(let path), .unreadable(let path), .downloading(let path):
                return .text(path.filenameStem)
            case .note(let text, _):
                if let title = NoteDocument.title(ofBody: text) {
                    return .text(title)
                }
                guard let path = note?.loaded?.path else {
                    return .newNote
                }
                return .text(path.filenameStem)
            }
        }

        // MARK: Public API

        /// Follows a link destination written in the open note.
        ///
        /// A link to another note opens it after saving the current text; a link to the open note changes nothing.
        /// Leave failures also show the session's banner.
        public func openLink(_ destination: String) async -> LinkOutcome {
            switch LinkTarget.resolve(destination: destination, from: note?.loaded?.path) {
            case .external(let url):
                return .external(url)
            case .ignored:
                return .ignored
            case .note(let path):
                return await enqueue { await self.openLinkedNoteStep(path) }.value
            }
        }

        /// Leaves the open note, scans the folder, then opens the folder's last note or a new one. `nil` means no
        /// usable folder.
        ///
        /// `changes` reports what happens in the new folder. The session consumes it after a successful switch and ends
        /// it otherwise; the stream should already be running when this is called, so a change made during the initial
        /// scan is applied after it. Without a stream the folder is not watched.
        ///
        /// - Returns: `.refused` when the open note's text could not be saved and `.unusable` when the folder cannot be
        ///   scanned; the previous folder and its watcher, if any, stay in use in both cases.
        @discardableResult
        public func setNotesFolder(
            _ newStore: FolderStore?,
            folderKey newKey: String,
            changes: AsyncStream<FolderChange>? = nil
        ) async -> FolderSwitch {
            await enqueue { await self.setNotesFolderStep(newStore, folderKey: newKey, changes: changes) }.value
        }

        /// Opens the note at `path`, saving the open note first.
        ///
        /// - Throws: `LeaveError.couldNotSave` when the open note's text could not be written; it stays open.
        public func open(_ path: NotePath) async throws(LeaveError) {
            let result = await enqueue { await self.openStep(path) }.value
            if case .failure(.leave(let error)) = result {
                throw error
            }
        }

        /// Opens the note at `path`, saving the open note first. Unlike ``open(_:)-(NotePath)``, a file that cannot be
        /// loaded fails instead of showing an unreadable placeholder; a too-large or undecodable note still shows its
        /// placeholder.
        ///
        /// - Throws: `OpenError.store` when the file is gone or cannot be read; `OpenError.leave` when the open
        ///   note's text could not be written, in which case it stays open.
        public func openExisting(_ path: NotePath) async throws(OpenError) {
            let result = await enqueue { await self.openStep(path, classifyingFailuresAsUnreadable: false) }.value
            try result.get()
        }

        /// Opens the note a ref names, saving the open note first. A ref that matches nothing triggers one rescan of
        /// the folder before it is given up on.
        ///
        /// - Parameter mode: the mode to show the note in, also when it is the note already shown. Without it the
        ///   opening rules of ``NoteOpenMode`` apply.
        /// - Throws: `OpenError.store` for an unknown, ambiguous or invalid ref or an unreadable note;
        ///   `OpenError.noFolder` before a folder is set; `OpenError.leave` when the open note's text could not be
        ///   written, in which case it stays open; the mode is not changed then.
        public func open(ref: String, mode: NoteOpenMode? = nil) async throws(OpenError) -> OpenedNote {
            let result = await enqueue { await self.openRefStep(ref, mode: mode) }.value
            return try result.get()
        }

        /// Switches the shown note between Edit and Preview. Does nothing while no note is shown. Neither the text nor
        /// the note's saved state changes.
        public func toggleMode() {
            guard note != nil else {
                return
            }
            setMode(mode == .markdown ? .visual : .markdown)
        }

        /// Shows the note before the current one in the history, in the mode and at the position it was left.
        ///
        /// Notes that are gone are skipped and dropped from the history.
        public func goBack() async -> HistoryMove {
            await move(.back)
        }

        /// Shows the note after the current one in the history, as ``goBack()`` does.
        public func goForward() async -> HistoryMove {
            await move(.forward)
        }

        /// Shows the neighbouring note of the history in `direction`, as ``goBack()`` and ``goForward()`` do.
        public func move(_ direction: NoteHistory.Direction) async -> HistoryMove {
            await enqueue { await self.moveStep(direction) }.value
        }

        /// Opens the folder's last note, or a new one when it is gone or none is remembered.
        public func openLastOrNew() async {
            await enqueue { await self.openLastOrNewStep() }.value
        }

        /// Shows a new empty note, saving the open note first. The note's file is created once its first line is
        /// finished or when the note is left.
        ///
        /// - Throws: `LeaveError.couldNotSave` when the open note's text could not be written; it stays open.
        public func newNote() async throws(LeaveError) {
            let result = await enqueue { await self.newNoteStep() }.value
            try result.get()
        }

        /// Creates a note in the notes root whose body is `# title`, with `tags`, and shows it with the cursor on the
        /// line below the heading. The open note is saved first.
        ///
        /// - Throws: `CreateNoteError.store` when the file could not be created, in which case the open note is
        ///   unchanged; `.leave` when the open note's text could not be written, in which case it stays open and the
        ///   new file is moved to the trash; `.noFolder` before a folder is set.
        public func createNote(title: String, tags: [Tag]) async throws(CreateNoteError) {
            let result = await enqueue { await self.createNoteStep(title: title, tags: tags) }.value
            try result.get()
        }

        /// Replaces the tags of the note at `path`, which is the open note or any other note in the folder. The open
        /// note's unsaved text is saved first, so the file has both.
        ///
        /// - Throws: `NoteMetadataEditError.couldNotSave` when the tags could not be written, or when `path` is the
        ///   open note and its text could not be written; `.notFound`, `.conflict`, `.unreadable` and
        ///   `.frontmatterInvalid` for the note being tagged. Nothing is changed then. Without a folder every
        ///   note is `.notFound`.
        public func setTags(_ tags: [Tag], of path: NotePath) async throws(NoteMetadataEditError) {
            let result = await enqueue {
                await self.editMetadataStep(of: path) { document throws(NoteEditError) in
                    try document.setTags(tags)
                }
            }.value
            try result.get()
        }

        /// Pins or unpins the note at `path`, which is the open note or any other note in the folder. The open note's
        /// unsaved text is saved first, so the file has both. Nothing is written when the note already is in the
        /// requested state.
        ///
        /// - Throws: `NoteMetadataEditError.couldNotSave` when the change could not be written, or when `path` is the
        ///   open note and its text could not be written; `.notFound`, `.conflict`, `.unreadable`,
        ///   `.notDownloaded` and `.frontmatterInvalid` for the note being changed. Nothing is changed then. Without
        ///   a folder every note is `.notFound`.
        public func setPinned(_ isPinned: Bool, of path: NotePath) async throws(NoteMetadataEditError) {
            let result = await enqueue {
                await self.editMetadataStep(of: path) { document throws(NoteEditError) in
                    try document.setPinned(isPinned)
                }
            }.value
            try result.get()
        }

        /// Whether the open note's file is pinned. `false` for a note without a file.
        public var isCurrentPinned: Bool {
            note?.hasFile == true && note?.loaded?.document.metadata.isPinned == true
        }

        /// Whether `setPinned(_:of:)` can change the open note: it has a file whose frontmatter is valid and whose
        /// content is on the device. `false` while the editor shows a message instead of a note.
        public var canPinCurrent: Bool {
            guard store != nil, let note, note.hasFile, !note.isDeletedElsewhere, let loaded = note.loaded else {
                return false
            }
            if case .invalid = loaded.document.frontmatterState {
                return false
            }
            return true
        }

        /// Reads the folder again so notes written by other apps or the CLI are listed. At most one scan of a folder
        /// runs at a time; a call while one is in flight waits for it. Nothing changes when the scan fails.
        public func rescanIndex() async {
            guard let store else {
                return
            }
            if let current = rescan, current.store === store {
                await current.task.value
                return
            }
            let task = Task {
                // A failed or cancelled scan leaves the index as it was, so there is nothing to show or retry
                let didScan = (try? await store.scan()) != nil
                if didScan, self.store === store {
                    self.indexRevision += 1
                    self.startConflictSweep(in: store)
                    self.requestDownloadsOfListedNotes(in: store)
                }
                if self.rescan?.store === store {
                    self.rescan = nil
                }
            }
            rescan = (store, task)
            await task.value
        }

        /// Records the text the user typed in the note shown at `revision`.
        public func edit(_ text: String, revision: Int) {
            guard revision == reloadRevision, var current = note else {
                return
            }
            current.text = text
            current.editVersion += 1
            note = current
            publishNote()
            guard current.loaded == nil else {
                if !current.isDeletedElsewhere {
                    scheduleAutosave()
                }
                return
            }
            if Self.hasFinishedFirstLine(text) {
                cancelAutosave()
                enqueue { await self.saveUntilClean() }
            }
        }

        /// Writes the open note now, creating its file when it has none and has text.
        ///
        /// - Returns: `false` when the text could not be written; it stays unsaved.
        @discardableResult
        public func saveNow() async -> Bool {
            cancelAutosave()
            return await enqueue { await self.saveUntilClean() }.value
        }

        /// Whether `trashCurrent()` has something to move to the trash: a note with a file, or one whose text is not
        /// empty or whitespace only. `false` while the editor shows a message instead of a note.
        public var canTrashCurrent: Bool {
            guard store != nil, let note else {
                return false
            }
            return note.hasFile || note.hasText
        }

        /// Saves the open note, moves its file to the trash and shows a new empty note. A note without a file and
        /// without text is only replaced; one with text gets its file first, so the text can be recovered from the
        /// trash.
        ///
        /// - Returns: `false` when saving or trashing failed; the note stays open.
        @discardableResult
        public func trashCurrent() async -> Bool {
            cancelAutosave()
            return await enqueue { await self.trashCurrentStep() }.value
        }

        /// Moves the note at `path` to the trash. The open note goes through ``trashCurrent()``, so its text is saved
        /// first and a new empty note is shown; any other note is moved as it is on disk.
        ///
        /// - Returns: `false` when there is no folder or the note could not be moved, for example because its file is
        ///   gone.
        @discardableResult
        public func trash(_ path: NotePath) async -> Bool {
            if isOpenNote(path) {
                cancelAutosave()
            }
            return await enqueue { await self.trashStep(path) }.value
        }

        /// Checks whether the open note's file changed since it was read. A note without unsaved edits reloads; one
        /// with them is left for the next save, which keeps the disk version as a conflict note. A file that moved is
        /// followed by its `id`.
        public func panelDidShow() async {
            await enqueue { await self.checkStep() }.value
            if let store, !pendingConflictVersionPaths.isEmpty {
                await keepAndShowConflictVersions(among: pendingConflictVersionPaths, in: store)
            }
        }

        /// Writes the text of a note whose file was deleted elsewhere as a new note in the notes folder, which then
        /// is the open note.
        ///
        /// - Returns: `false` when the note is not deleted elsewhere or the text could not be written.
        @discardableResult
        public func saveAsNewNote() async -> Bool {
            cancelAutosave()
            return await enqueue { await self.saveAsNewNoteStep() }.value
        }

        /// Saves the open note so the app can quit.
        ///
        /// - Returns: `false` when its text could not be written anywhere; quitting would lose it.
        public func prepareToQuit() async -> Bool {
            cancelAutosave()
            return await enqueue { await self.quitStep() }.value
        }

        /// A consistent snapshot of the open note for an overlay. It runs after any in-flight save and refreshes the
        /// note's index entry first, so a reload that did not re-index is reflected. It never changes `indexRevision`,
        /// because observers of that value call this method.
        public func shownNoteDetails() async -> ShownNoteDetails {
            await enqueue { await self.shownNoteDetailsStep() }.value
        }

        /// The path of the open note while its file exists, following renames the session has noticed. It is `nil`
        /// for a new note that has no file yet, for a note whose file was deleted elsewhere, and when no note is open.
        public var shownNotePath: NotePath? {
            note?.hasFile == true ? note?.loaded?.path : nil
        }

        // Resolves when the latest conflict version sweep has finished
        func waitUntilConflictSweepSettled() async {
            await conflictSweep?.value
        }

        // Resolves when the latest download requests for listed notes have been made
        func waitUntilDownloadRequestsSettled() async {
            await downloadRequests?.value
        }

        // Resolves when the operation chain is empty and every autosave and download check whose deadline has passed
        // has run
        func waitUntilIdle() async {
            while true {
                let version = chainVersion
                await chainTail?.value
                if let pending = pendingAutosave, pending.hasDeadlinePassed() {
                    await pending.task.value
                    continue
                }
                if let tick = downloadTick, tick.hasDeadlinePassed() {
                    await tick.task.value
                    continue
                }
                if version == chainVersion {
                    return
                }
            }
        }

        // MARK: Chain

        @discardableResult
        func enqueue<Output: Sendable>(_ operation: @escaping @MainActor () async -> Output) -> Task<
            Output, Never
        > {
            let previous = chainTail
            chainVersion += 1
            let task = Task { @MainActor in
                await previous?.value
                return await operation()
            }
            chainTail = Task { @MainActor in
                _ = await task.value
            }
            return task
        }

        // MARK: Autosave

        private func scheduleAutosave() {
            cancelAutosave()
            let generation = autosaveGeneration
            pendingAutosave = scheduler.schedule(Self.autosaveDelay) { [weak self] in
                self?.autosaveDidFire(generation: generation)
            }
        }

        private func cancelAutosave() {
            pendingAutosave?.task.cancel()
            pendingAutosave = nil
            autosaveGeneration += 1
        }

        private func autosaveDidFire(generation: Int) {
            guard generation == autosaveGeneration else {
                return
            }
            pendingAutosave = nil
            enqueue { _ = await self.saveStep(creating: false) }
        }

        // MARK: Download check

        private func scheduleDownloadTick() {
            cancelDownloadTick()
            let generation = downloadTickGeneration
            downloadTick = scheduler.schedule(Self.downloadCheckInterval) { [weak self] in
                self?.downloadTickDidFire(generation: generation)
            }
        }

        private func cancelDownloadTick() {
            downloadTick?.task.cancel()
            downloadTick = nil
            downloadTickGeneration += 1
        }

        private func downloadTickDidFire(generation: Int) {
            guard generation == downloadTickGeneration else {
                return
            }
            downloadTick = nil
            enqueue {
                await self.checkStep()
                if case .downloading = self.content, self.downloadTick == nil {
                    self.scheduleDownloadTick()
                }
            }
        }

        // MARK: Steps

        private func setNotesFolderStep(
            _ newStore: FolderStore?,
            folderKey newKey: String,
            changes: AsyncStream<FolderChange>?
        ) async -> FolderSwitch {
            let oldStore = store
            let discardable: LoadedNote?
            switch await settleCurrentNote() {
            case .failure:
                endStream(changes)
                return .refused
            case .success(let candidate):
                discardable = candidate
            }
            display(.placeholder(.loading))
            if let oldStore {
                await discard(discardable, in: oldStore)
            }
            guard let newStore else {
                stopWatching()
                endStream(changes)
                store = nil
                folderKey = nil
                history.clear()
                requestedDownloads = []
                cancelOpenedNoteDownloads()
                display(.placeholder(.noFolder))
                return .switched
            }
            do {
                try await newStore.scan()
            } catch {
                endStream(changes)
                if let oldStore {
                    display(await lastTarget(in: oldStore))
                } else {
                    display(.placeholder(.noFolder))
                }
                return .unusable
            }
            store = newStore
            if folderKey != newKey {
                history.clear()
            }
            folderKey = newKey
            requestedDownloads = []
            cancelOpenedNoteDownloads()
            rememberedValue = nil
            indexRevision += 1
            startWatching(changes, store: newStore)
            startConflictSweep(in: newStore)
            requestDownloadsOfListedNotes(in: newStore)
            display(await lastTarget(in: newStore))
            return .switched
        }

        // A stream is ended by cancelling a task that iterates it: cancellation ends the iteration, which runs the
        // stream's termination handler and so stops its producer
        private func endStream(_ changes: AsyncStream<FolderChange>?) {
            guard let changes else {
                return
            }
            Task { for await _ in changes {} }.cancel()
        }

        private func stopWatching() {
            watchTask?.cancel()
            watchTask = nil
            conflictSweep?.cancel()
            conflictSweep = nil
            watchGeneration += 1
            isWatching = false
            hasReportedApplyFailure = false
            hasReportedConflictVersionFailure = false
            pendingConflictVersionPaths = []
        }

        private func startWatching(_ changes: AsyncStream<FolderChange>?, store watchedStore: FolderStore) {
            stopWatching()
            guard let changes else {
                return
            }
            let generation = watchGeneration
            isWatching = true
            watchTask = Task { [weak self] in
                for await change in changes {
                    guard let self, self.store === watchedStore else {
                        return
                    }
                    await self.applyWatched(change, to: watchedStore)
                }
                self?.watchDidEnd(generation: generation)
            }
        }

        private func watchDidEnd(generation: Int) {
            guard generation == watchGeneration else {
                return
            }
            watchTask = nil
            isWatching = false
        }

        private func applyWatched(_ change: FolderChange, to watchedStore: FolderStore) async {
            // A scan that is already running may have read the folder before this change happened
            if case .everything = change, let running = rescan, running.store === watchedStore {
                await running.task.value
            }
            var changedPaths: Set<NotePath> = []
            var metadataOnlyPaths: Set<NotePath> = []
            if case .notes(let paths, let metadataOnly) = change {
                changedPaths = paths
                metadataOnlyPaths = metadataOnly
            }
            var isMetadataOnly = changedPaths.isEmpty && change != .everything
            // A completed download may be reported as a change of metadata only
            if isMetadataOnly, await hasNotDownloadedNote(among: metadataOnlyPaths, in: watchedStore) {
                isMetadataOnly = false
            }
            var check: Task<Void, Never>?
            if !isMetadataOnly {
                do {
                    try await watchedStore.apply(change)
                } catch is CancellationError {
                    return
                } catch {
                    // An unreadable folder keeps the index, and the open note is not judged against it
                    if !hasReportedApplyFailure, store === watchedStore {
                        hasReportedApplyFailure = true
                        onWatchFailure?(error)
                    }
                    return
                }
                guard store === watchedStore else {
                    return
                }
                hasReportedApplyFailure = false
                indexRevision += 1
                // Queued before the version lookups so that observers of the new revision find the check queued
                check = enqueue { await self.checkStep() }
                if change == .everything {
                    startConflictSweep(in: watchedStore)
                }
                requestDownloadsOfListedNotes(in: watchedStore)
            } else if case .downloading = content {
                check = enqueue { await self.checkStep() }
            }
            var written: [NotePath: [NotePath]] = [:]
            if change != .everything {
                written = await keepConflictVersions(
                    among: changedPaths.union(metadataOnlyPaths).union(pendingConflictVersionPaths),
                    in: watchedStore
                )
                guard store === watchedStore else {
                    return
                }
            }
            if !written.isEmpty {
                indexRevision += 1
                check = check ?? enqueue { await self.checkStep() }
            }
            await check?.value
            if !written.isEmpty {
                await enqueue { await self.showConflictBanner(for: written, in: watchedStore) }.value
            }
        }

        private func hasNotDownloadedNote(among paths: Set<NotePath>, in watchedStore: FolderStore) async -> Bool {
            for path in paths {
                if await watchedStore.summary(at: path)?.isDownloaded == false {
                    return true
                }
            }
            return false
        }

        private func openStep(
            _ path: NotePath,
            classifyingFailuresAsUnreadable: Bool = true,
            mode requested: NoteOpenMode? = nil
        ) async -> Result<Void, OpenError> {
            guard let store else {
                return .success(())
            }
            if note?.loaded?.path == path {
                await checkStep()
                // A check can replace the shown note, and then the request still has to open it
                if note?.loaded?.path == path {
                    if let requested {
                        setMode(requested)
                    }
                    return .success(())
                }
            }
            let target: Target
            switch await loadTarget(path, in: store) {
            case .success(let loaded):
                target = loaded
            case .failure(let error):
                guard classifyingFailuresAsUnreadable else {
                    return .failure(.store(error))
                }
                target = .placeholder(.unreadable(path))
            }
            return await switchNote(to: target, in: store, mode: requested).mapError { .leave($0) }
        }

        private func openLinkedNoteStep(_ linked: NotePath) async -> LinkOutcome {
            guard let store else {
                return .unavailable
            }
            let path: NotePath
            do throws(StoreError) {
                // Resolving by path needs no rescan; a missing file stays missing
                path = try await store.resolve(linked.description)
            } catch {
                return .unavailable
            }
            switch await openStep(path, classifyingFailuresAsUnreadable: false) {
            case .success:
                return .opened
            case .failure:
                return .unavailable
            }
        }

        private func openRefStep(_ ref: String, mode: NoteOpenMode?) async -> Result<OpenedNote, OpenError> {
            guard let store else {
                return .failure(.noFolder)
            }
            let path: NotePath
            do throws(StoreError) {
                path = try await resolvedPath(of: ref, in: store)
            } catch {
                return .failure(.store(error))
            }
            if case .failure(let error) = await openStep(path, classifyingFailuresAsUnreadable: false, mode: mode) {
                return .failure(error)
            }
            let loaded = note?.loaded
            let id: NoteID?
            if let loadedID = loaded?.document.metadata.id {
                id = loadedID
            } else {
                id = await store.summary(at: path)?.id
            }
            return .success(OpenedNote(id: id, path: loaded?.path ?? path))
        }

        private func resolvedPath(of ref: String, in store: FolderStore) async throws(StoreError) -> NotePath {
            do throws(StoreError) {
                return try await store.resolve(ref)
            } catch .unknownRef {
                // A note another process wrote after the last scan is found by the rescan; a failed rescan leaves the
                // reference unknown
                guard (try? await store.scan()) != nil else {
                    throw .unknownRef(ref)
                }
                indexRevision += 1
                return try await store.resolve(ref)
            }
        }

        private func openLastOrNewStep() async {
            guard let store else {
                return
            }
            _ = await switchNote(to: await lastTarget(in: store), in: store)
        }

        private func newNoteStep() async -> Result<Void, LeaveError> {
            guard let store else {
                return .success(())
            }
            if let current = note, current.loaded == nil, current.text.allSatisfy(\.isWhitespace) {
                return .success(())
            }
            return await switchNote(to: .note(.empty), in: store)
        }

        private func createNoteStep(title: String, tags: [Tag]) async -> Result<Void, CreateNoteError> {
            guard let store else {
                return .failure(.noFolder)
            }
            let created: LoadedNote
            do throws(StoreError) {
                created = try await store.create(body: NoteBody.withTitle(title, body: ""), tags: tags)
            } catch {
                return .failure(.store(error))
            }
            let target = Target.note(
                OpenNote(loaded: created, isCreatedInSession: true, text: created.document.body)
            )
            let outcome = await switchNote(to: target, in: store, selection: .end)
            if case .failure = outcome {
                // The file holds only the heading and tags, so a failed removal leaves an ordinary note behind
                _ = try? await store.trash(created.path)
            }
            indexRevision += 1
            if case .failure(let error) = outcome {
                return .failure(.leave(error))
            }
            return .success(())
        }

        private func editMetadataStep(
            of path: NotePath,
            change: (inout NoteDocument) throws(NoteEditError) -> Void
        ) async -> Result<Void, NoteMetadataEditError> {
            guard let store else {
                return .failure(.notFound)
            }
            var didSaveOpenNote = true
            if note?.loaded != nil, note?.isDeletedElsewhere == false {
                await checkStep()
                if note?.isDeletedElsewhere == false {
                    didSaveOpenNote = await saveUntilClean()
                }
            }
            guard let current = note, let loaded = current.loaded, loaded.path == path else {
                return await editMetadataOfOtherNote(at: path, in: store, change: change)
            }
            guard !current.isDeletedElsewhere else {
                return .failure(.notFound)
            }
            guard didSaveOpenNote else {
                return .failure(.couldNotSave)
            }
            let saved: LoadedNote?
            switch await applyMetadataChange(change, to: loaded, body: current.text, in: store) {
            case .success(let result):
                saved = result
            case .failure(let error):
                return .failure(error)
            }
            guard let saved else {
                return .success(())
            }
            // The text typed during the write stays dirty; the next save writes it over the saved document
            if var latest = note {
                latest.loaded = saved
                latest.isCreatedInSession = false
                note = latest
            }
            remember()
            return .success(())
        }

        private func editMetadataOfOtherNote(
            at path: NotePath,
            in store: FolderStore,
            change: (inout NoteDocument) throws(NoteEditError) -> Void
        ) async -> Result<Void, NoteMetadataEditError> {
            let loaded: LoadedNote
            do throws(StoreError) {
                // No size limit: a metadata edit does not need the editor's
                loaded = try await store.load(path, waitingForDownload: false)
            } catch {
                return .failure(Self.metadataEditError(for: error))
            }
            return await applyMetadataChange(change, to: loaded, body: nil, in: store).map { _ in () }
        }

        /// Applies `change` to `loaded`, with `body` as its text when given.
        ///
        /// - Returns: the saved note, or `nil` when the serialised file would not change, in which case nothing is
        ///   written. The index revision is bumped after a write.
        private func applyMetadataChange(
            _ change: (inout NoteDocument) throws(NoteEditError) -> Void,
            to loaded: LoadedNote,
            body: String?,
            in store: FolderStore
        ) async -> Result<LoadedNote?, NoteMetadataEditError> {
            var changed = loaded
            do throws(NoteEditError) {
                try change(&changed.document)
            } catch {
                return .failure(.frontmatterInvalid)
            }
            if let body {
                changed.document.body = body
            }
            guard changed.document.serialized() != loaded.document.serialized() else {
                return .success(nil)
            }
            do throws(StoreError) {
                let saved = try await store.save(changed)
                indexRevision += 1
                return .success(saved)
            } catch {
                return .failure(Self.metadataEditError(for: error))
            }
        }

        private static func metadataEditError(for error: StoreError) -> NoteMetadataEditError {
            switch error {
            case .notFound:
                .notFound
            case .conflict:
                .conflict
            case .invalidEncoding:
                .unreadable
            case .frontmatterInvalid:
                .frontmatterInvalid
            case .notDownloaded:
                .notDownloaded
            default:
                .couldNotSave
            }
        }

        private func trashCurrentStep() async -> Bool {
            guard let store, let current = note else {
                return false
            }
            if current.isDeletedElsewhere {
                return await trashDeletedNote(in: store)
            }
            if current.hasFile || current.hasText {
                guard await saveUntilClean() else {
                    if note?.isDeletedElsewhere == true {
                        return await trashDeletedNote(in: store)
                    }
                    return false
                }
                guard let path = note?.loaded?.path else {
                    return false
                }
                guard await trashRemovingHistory(path, in: store) else {
                    return false
                }
                indexRevision += 1
            }
            display(.note(.empty))
            return true
        }

        private func trashStep(_ path: NotePath) async -> Bool {
            guard let store else {
                return false
            }
            if isOpenNote(path) {
                return await trashCurrentStep()
            }
            guard await trashRemovingHistory(path, in: store) else {
                return false
            }
            indexRevision += 1
            return true
        }

        // The keys are read before the trash, which can take the note out of the store, and dropped only once it worked
        private func trashRemovingHistory(_ path: NotePath, in store: FolderStore) async -> Bool {
            let keys = await historyKeys(of: path, in: store)
            do throws(StoreError) {
                _ = try await store.trash(path)
            } catch {
                return false
            }
            keys.forEach { history.remove($0) }
            return true
        }

        // The `id` of a trashed note can pass to a duplicate, so its entries must go by both keys
        private func historyKeys(of path: NotePath, in store: FolderStore) async -> [NoteHistory.Key] {
            var keys = [NoteHistory.Key.path(path)]
            if let id = await store.summary(at: path)?.id {
                keys.append(.id(id))
            }
            return keys
        }

        private func isOpenNote(_ path: NotePath) -> Bool {
            guard let current = note, !current.isDeletedElsewhere else {
                return false
            }
            return current.loaded?.path == path
        }

        // The text of a note whose file is gone exists only in the editor, so it goes to a new file before that file is
        // trashed; when that fails the note stays open
        private func trashDeletedNote(in store: FolderStore) async -> Bool {
            guard let current = note, current.isDeletedElsewhere else {
                return false
            }
            if current.hasText {
                do throws(StoreError) {
                    let created = try await store.create(body: current.text)
                    _ = try await store.trash(created.path)
                } catch {
                    return false
                }
                indexRevision += 1
            }
            display(.note(.empty))
            return true
        }

        // Loads before the open note is left, so the swap itself needs no suspension
        private func switchNote(
            to target: Target,
            in store: FolderStore,
            selection: NoteReload.Selection = .start,
            mode requested: NoteOpenMode? = nil,
            movingThroughHistory direction: NoteHistory.Direction? = nil
        ) async -> Result<Void, LeaveError> {
            // Read before the save suspends, so the position matches the text that is saved
            let leavingPosition = currentPosition?()
            switch await settleCurrentNote() {
            case .failure(let error):
                return .failure(error)
            case .success(let discardable):
                // The entry describes the note as it is after the leave
                if discardable == nil, !isShown(target),
                    let entry = await leavingEntry(in: store, position: leavingPosition)
                {
                    // A new visit forgets forward; a move records onto the stack it is not taking from
                    switch direction {
                    case nil:
                        history.record(entry, onto: .back, clearingForward: true)
                    case .back:
                        history.record(entry, onto: .forward)
                    case .forward:
                        history.record(entry, onto: .back)
                    }
                }
                display(target, selection: selection, mode: requested)
                await discard(discardable, in: store)
                return .success(())
            }
        }

        private func moveStep(_ direction: NoteHistory.Direction) async -> HistoryMove {
            guard let store else {
                return .nothingToOpen
            }
            while let entry = history.take(direction) {
                guard let target = await resolveTarget(for: entry, in: store) else {
                    continue
                }
                // A note emptied elsewhere since it was left opens in Edit
                var requested: NoteOpenMode?
                if case .note(let opened) = target, opened.hasText {
                    requested = entry.mode
                }
                let result = await switchNote(
                    to: target,
                    in: store,
                    selection: entry.position.map(NoteReload.Selection.restore) ?? .start,
                    mode: requested,
                    movingThroughHistory: direction
                )
                if case .failure = result {
                    history.record(entry, onto: direction)
                    return .refused
                }
                return .opened
            }
            return .nothingToOpen
        }

        // `nil` when the note is gone or already shown, so the move goes on to the next entry
        private func resolveTarget(for entry: NoteHistory.Entry, in store: FolderStore) async -> Target? {
            guard let path = await resolvedPath(of: entry.key, in: store) else {
                return nil
            }
            let target: Target
            switch await loadTarget(path, in: store) {
            case .success(let loaded):
                target = loaded
            case .failure(.notFound):
                return nil
            case .failure:
                target = .placeholder(.unreadable(path))
            }
            return isShown(target) ? nil : target
        }

        private func resolvedPath(of key: NoteHistory.Key, in store: FolderStore) async -> NotePath? {
            switch key {
            case .id(let id):
                return await store.path(for: id)
            case .path(let path):
                return await store.summary(at: path) == nil ? nil : path
            }
        }

        // A note without a file, or whose file is gone, cannot be returned to
        private func leavingEntry(in store: FolderStore, position: NotePosition?) async -> NoteHistory.Entry? {
            if let current = note {
                guard current.hasFile, let loaded = current.loaded else {
                    return nil
                }
                let key: NoteHistory.Key
                // A copied file carries its original's `id`, which the index resolves to the original
                if let id = loaded.document.metadata.id, await store.path(for: id) == loaded.path {
                    key = .id(id)
                } else {
                    key = .path(loaded.path)
                }
                return NoteHistory.Entry(key: key, mode: mode, position: position)
            }
            switch content {
            case .tooLarge(let path), .unreadable(let path), .downloading(let path):
                return NoteHistory.Entry(key: .path(path), mode: .markdown, position: nil)
            case .loading, .noFolder, .note:
                return nil
            }
        }

        // Saves the open note until it is clean; a note created in this session and left empty is returned so it can
        // be removed after the next note is shown
        private func settleCurrentNote() async -> Result<LoadedNote?, LeaveError> {
            guard note != nil else {
                return .success(nil)
            }
            cancelAutosave()
            guard await saveUntilClean() else {
                guard await writeDeletedNoteAsNew() else {
                    banner = .leaveRefused
                    return .failure(.couldNotSave)
                }
                return .success(nil)
            }
            guard let current = note, current.isCreatedInSession, let loaded = current.loaded,
                current.text.allSatisfy(\.isWhitespace)
            else {
                return .success(nil)
            }
            return .success(loaded)
        }

        private func quitStep() async -> Bool {
            switch await settleCurrentNote() {
            case .failure:
                return false
            case .success(let discardable):
                if let store {
                    await discard(discardable, in: store)
                }
                return true
            }
        }

        // Leaving a note whose file is gone must not drop its unsaved text
        private func writeDeletedNoteAsNew() async -> Bool {
            guard let store, let current = note, current.isDeletedElsewhere, current.isDirty else {
                return false
            }
            if current.text.allSatisfy(\.isWhitespace) {
                return true
            }
            do throws(StoreError) {
                _ = try await store.create(body: current.text)
            } catch {
                return false
            }
            indexRevision += 1
            onNoteSaved?()
            return true
        }

        private func saveAsNewNoteStep() async -> Bool {
            guard let store, let current = note, current.isDeletedElsewhere else {
                return false
            }
            let version = current.editVersion
            if current.text.allSatisfy(\.isWhitespace) {
                display(.note(.empty))
                return true
            }
            let created: LoadedNote
            do throws(StoreError) {
                created = try await store.create(body: current.text)
            } catch {
                return false
            }
            guard let latest = note else {
                return true
            }
            note = OpenNote(
                loaded: created,
                isCreatedInSession: false,
                text: latest.text,
                editVersion: latest.editVersion,
                savedVersion: version
            )
            banner = nil
            publishNote()
            indexRevision += 1
            remember()
            onNoteSaved?()
            if note?.isDirty == true {
                scheduleAutosave()
            }
            return true
        }

        private func saveUntilClean() async -> Bool {
            var raceCount = 0
            while note?.isDirty == true {
                if note?.isDeletedElsewhere == true {
                    return false
                }
                switch await saveStep(creating: true) {
                case .saved:
                    raceCount = 0
                case .raced:
                    raceCount += 1
                    if raceCount >= Self.maximumRaceRetries {
                        return false
                    }
                case .failed:
                    return false
                }
            }
            return true
        }

        // Writes the text as of now, leaving the note dirty when edits arrive during the write; a note without a file
        // is created only when `creating` is set and it has text
        private func saveStep(creating: Bool) async -> SaveOutcome {
            guard let store, let current = note, current.isDirty else {
                return .saved
            }
            guard !current.isDeletedElsewhere else {
                return .failed
            }
            let version = current.editVersion
            let text = current.text
            var saved: LoadedNote?
            var conflictNote: NotePath?
            do throws(StoreError) {
                if var loaded = current.loaded {
                    loaded.document.body = text
                    do throws(StoreError) {
                        saved = try await store.save(loaded)
                    } catch .conflict {
                        // The file on disk differs from the version that was read
                        let result = try await store.saveKeepingConflict(loaded)
                        saved = result.saved
                        conflictNote = result.conflictNote
                    }
                } else if text.allSatisfy(\.isWhitespace) {
                    guard creating else {
                        return .saved
                    }
                } else if creating {
                    saved = try await store.create(body: text)
                } else {
                    return .saved
                }
            } catch {
                guard case .notFound = error else {
                    banner = .saveFailed
                    return .failed
                }
                if await followMovedNote() {
                    return .raced
                }
                markDeletedElsewhere()
                return .failed
            }
            indexRevision += 1
            if let conflictNote {
                banner = .conflictSaved(conflictNote)
                guard let saved else {
                    return .raced
                }
                finishSave(saved, version: version)
                onNoteSaved?()
                return .saved
            }
            finishSave(saved, version: version)
            if banner == .saveFailed || banner == .leaveRefused {
                banner = nil
            }
            if saved != nil {
                onNoteSaved?()
            }
            return .saved
        }

        private func finishSave(_ saved: LoadedNote?, version: Int) {
            guard var updated = note else {
                return
            }
            if let saved {
                updated.loaded = saved
            }
            updated.savedVersion = version
            note = updated
            publishNote()
            remember()
        }

        // MARK: External changes

        private func shownNoteDetailsStep() async -> ShownNoteDetails {
            guard let current = note else {
                return .noNote
            }
            if current.isDeletedElsewhere {
                return .deletedElsewhere
            }
            guard let loaded = current.loaded else {
                return .noFile
            }
            let title = loaded.document.title(fallback: loaded.path.filenameStem)
            guard let store else {
                return .unavailable(title: title)
            }
            do throws(StoreError) {
                try await store.refresh(loaded.path)
            } catch {
                return .unavailable(title: title)
            }
            guard let summary = await store.summary(at: loaded.path), summary.isReadable else {
                return .unavailable(title: title)
            }
            return .summary(summary, isDirty: current.isDirty, banner: banner)
        }

        func checkStep() async {
            guard let store else {
                return
            }
            guard let current = note else {
                await restoreReadablePlaceholder(in: store)
                return
            }
            guard let loaded = current.loaded else {
                return
            }
            if current.isDeletedElsewhere {
                await restoreReappearedNote(loaded, in: store)
                return
            }
            do throws(StoreError) {
                guard
                    let changed = try await store.changedVersion(
                        of: loaded,
                        maximumSize: maximumNoteSize,
                        waitingForDownload: false
                    )
                else {
                    return
                }
                guard let latest = note, !latest.isDirty, latest.loaded?.path == loaded.path else {
                    return
                }
                displayClean(changed, isCreatedInSession: latest.isCreatedInSession)
            } catch {
                switch error {
                case .notFound:
                    if !(await followMovedNote()) {
                        markDeletedElsewhere()
                    }
                case .tooLarge:
                    if note?.isDirty == false {
                        display(.placeholder(.tooLarge(loaded.path)))
                    }
                case .invalidEncoding:
                    if note?.isDirty == false {
                        display(.placeholder(.unreadable(loaded.path)))
                    }
                default:
                    // A note that is not downloaded keeps the editor's text; the next check compares it with the file
                    // once the content is back
                    break
                }
            }
        }

        private func displayClean(_ loaded: LoadedNote, isCreatedInSession: Bool) {
            display(.note(OpenNote(loaded: loaded, isCreatedInSession: isCreatedInSession, text: loaded.document.body)))
        }

        // A file seen too large or undecodable may only have been caught midway through an external write, so the
        // placeholder gives way once the file reads cleanly again
        private func restoreReadablePlaceholder(in store: FolderStore) async {
            let shown = content
            let path: NotePath
            switch shown {
            case .tooLarge(let placeholderPath), .unreadable(let placeholderPath):
                path = placeholderPath
            case .downloading(let downloadingPath):
                await openDownloadedNote(downloadingPath, shown: shown, in: store)
                return
            default:
                return
            }
            // A file that still does not read cleanly, or is not downloaded, keeps its placeholder
            guard let recovered = try? await store.load(path, maximumSize: maximumNoteSize, waitingForDownload: false),
                self.store === store,
                note == nil, content == shown
            else {
                return
            }
            displayClean(recovered, isCreatedInSession: false)
        }

        // The placeholder of a note that is downloading gives way as soon as the content is on the device
        private func openDownloadedNote(_ path: NotePath, shown: Content, in store: FolderStore) async {
            guard store.isContentLocal(of: path) else {
                return
            }
            // The switcher lists the note by filename until its entry is read again, and a watcher event may not come
            // when the download completes; a failed refresh leaves the entry for the next scan
            if (try? await store.refresh(path)) != nil {
                indexRevision += 1
            }
            guard case .success(let target) = await loadTarget(path, in: store, requestsDownload: false),
                self.store === store, note == nil, content == shown
            else {
                return
            }
            if case .placeholder(.downloading) = target {
                return
            }
            display(target)
        }

        // A file that vanishes and comes back (an editor saving by delete and create, a sync tool) must not leave a clean
        // note flagged as deleted; a note with unsaved edits keeps its banner so the user decides
        private func restoreReappearedNote(_ loaded: LoadedNote, in store: FolderStore) async {
            // A file that is still missing keeps the deleted banner
            guard note?.isDirty == false,
                let reappeared = try? await store.load(
                    loaded.path,
                    maximumSize: maximumNoteSize,
                    waitingForDownload: false
                ),
                self.store === store, let latest = note, latest.isDeletedElsewhere, !latest.isDirty,
                latest.loaded?.path == loaded.path
            else {
                return
            }
            displayClean(reappeared, isCreatedInSession: latest.isCreatedInSession)
        }

        // Looks the open note up by `id`, scanning only when the index does not know another path for it, and reports
        // whether the note now lives at its new path
        private func followMovedNote() async -> Bool {
            guard let store, let loaded = note?.loaded, let id = loaded.document.metadata.id else {
                return false
            }
            var movedPath = await store.path(for: id)
            if movedPath == nil || movedPath == loaded.path {
                // A failed rescan or load leaves the note flagged as deleted, which keeps its text safe
                guard (try? await store.scan()) != nil else {
                    return false
                }
                indexRevision += 1
                movedPath = await store.path(for: id)
            }
            guard let path = movedPath, path != loaded.path,
                let moved = try? await store.load(path, maximumSize: maximumNoteSize, waitingForDownload: false),
                var latest = note, latest.loaded?.path == loaded.path
            else {
                return false
            }
            if latest.isDirty {
                // A moved note that was also changed cannot be saved over without losing the other version
                guard Data(moved.document.serialized().utf8) == Data(loaded.document.serialized().utf8) else {
                    return false
                }
                latest.loaded = moved
                note = latest
            } else if moved.document.body == latest.text {
                latest.loaded = moved
                note = latest
            } else {
                displayClean(moved, isCreatedInSession: latest.isCreatedInSession)
            }
            remember()
            return true
        }

        private func markDeletedElsewhere() {
            guard var current = note else {
                return
            }
            cancelAutosave()
            current.isDeletedElsewhere = true
            note = current
            banner = .deletedElsewhere
        }

        private func discard(_ candidate: LoadedNote?, in store: FolderStore) async {
            guard let candidate else {
                return
            }
            // A note left on disk empty is harmless, so a failed removal is not worth reporting
            _ = try? await store.discardIfEmpty(candidate)
            indexRevision += 1
        }

        // MARK: Loading and display

        private func loadTarget(
            _ path: NotePath,
            in store: FolderStore,
            // Asks the provider to download a note that is not local; the load itself never waits for the download
            requestsDownload: Bool = true
        ) async -> Result<Target, StoreError> {
            do throws(StoreError) {
                let loaded = try await store.load(path, maximumSize: maximumNoteSize, waitingForDownload: false)
                return .success(.note(OpenNote(loaded: loaded, isCreatedInSession: false, text: loaded.document.body)))
            } catch {
                switch error {
                case .tooLarge:
                    return .success(.placeholder(.tooLarge(path)))
                case .invalidEncoding:
                    return .success(.placeholder(.unreadable(path)))
                case .notDownloaded:
                    if requestsDownload {
                        requestDownloadOfOpenedNote(path, in: store)
                    }
                    return .success(.placeholder(.downloading(path)))
                default:
                    return .failure(error)
                }
            }
        }

        private func lastTarget(in store: FolderStore) async -> Target {
            guard let folderKey,
                let stored = uiState.lastNote(forFolder: folderKey),
                let reference = LastNoteReference(storedValue: stored)
            else {
                return .note(.empty)
            }
            let path: NotePath? =
                switch reference {
                case .id(let id):
                    await store.path(for: id)
                case .path(let path):
                    path
                }
            guard let path, case .success(let target) = await loadTarget(path, in: store) else {
                return .note(.empty)
            }
            return target
        }

        // Replaces the shown note and tells the view, with no suspension in between
        private func display(
            _ target: Target,
            selection: NoteReload.Selection = .start,
            mode requested: NoteOpenMode? = nil
        ) {
            let isSameNote = isShown(target)
            if !isSameNote {
                shownNoteRevision += 1
            }
            cancelAutosave()
            banner = nil
            let text: String
            let resolvedMode: NoteOpenMode
            switch target {
            case .note(let opened):
                note = opened
                text = opened.text
                content = .note(text: text, isDirty: false)
                resolvedMode = NoteOpenMode.resolve(
                    setting: openNotesIn,
                    isNew: opened.loaded == nil || opened.isCreatedInSession,
                    body: text,
                    requested: requested,
                    current: isSameNote ? mode : nil
                )
            case .placeholder(let placeholder):
                note = nil
                text = ""
                content = placeholder
                resolvedMode = .markdown
            }
            mode = resolvedMode
            cancelDownloadTick()
            if case .downloading = content {
                scheduleDownloadTick()
            }
            reloadRevision += 1
            onReload?(
                NoteReload(
                    text: text,
                    revision: reloadRevision,
                    selection: isSameNote ? .keep : selection,
                    mode: resolvedMode
                )
            )
            remember()
        }

        private func setMode(_ newMode: NoteOpenMode) {
            guard newMode != mode else {
                return
            }
            mode = newMode
            onModeChange?(newMode)
        }

        private func isShown(_ target: Target) -> Bool {
            guard case .note(let opened) = target, let shown = note?.loaded, let incoming = opened.loaded else {
                return false
            }
            if shown.path == incoming.path {
                return true
            }
            guard let shownID = shown.document.metadata.id else {
                return false
            }
            return shownID == incoming.document.metadata.id
        }

        private func publishNote() {
            if let note {
                content = .note(text: note.text, isDirty: note.isDirty)
            }
        }

        private func remember() {
            guard let folderKey, let loaded = note?.loaded else {
                return
            }
            let reference: LastNoteReference =
                if let id = loaded.document.metadata.id { .id(id) } else { .path(loaded.path) }
            guard reference.storedValue != rememberedValue else {
                return
            }
            rememberedValue = reference.storedValue
            uiState.setLastNote(reference.storedValue, forFolder: folderKey)
        }

        private static func hasFinishedFirstLine(_ text: String) -> Bool {
            guard let lineBreak = text.firstIndex(where: \.isNewline) else {
                return false
            }
            return text[..<lineBreak].contains { !$0.isWhitespace }
        }
    }
#endif
