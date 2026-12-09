#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import Observation

    /// What the menu bar menu shows: the pinned and the newest notes, the hotkey and the warnings.
    ///
    /// The pinned and recent lists and the conflict note count are recomputed by ``refresh()``; the view calls it
    /// whenever the session's `indexRevision` changes.
    @MainActor
    @Observable
    public final class MenuModel {
        /// Why the hotkey is not active.
        public enum HotKeyProblem: Equatable, Sendable {
            case unavailable
            case optionOnly
        }

        public static let recentNoteCount = 5
        public static let pinnedNoteCount = 10

        /// The pinned notes, newest first, at most ``pinnedNoteCount``.
        public private(set) var pinnedNotes: [NoteSummary] = []
        /// The newest notes that are not pinned, at most ``recentNoteCount``.
        public private(set) var recentNotes: [NoteSummary] = []
        public private(set) var hotkey: Shortcut?
        public private(set) var warnings: [AppWarning] = []

        @ObservationIgnored private let session: EditorSession
        @ObservationIgnored private var store: FolderStore?
        @ObservationIgnored private var settingsWarnings: [SettingsWarning] = []
        @ObservationIgnored private var isConfigInvalid = false
        @ObservationIgnored private var hotKeyProblem: HotKeyProblem?
        @ObservationIgnored private var controlServerError: ControlServerError?
        @ObservationIgnored private var conflictNoteCount = 0

        public init(session: EditorSession) {
            self.session = session
        }

        // MARK: Public API

        /// The revision of the session's index the model reads; the view re-runs ``refresh()`` when it changes.
        public var indexRevision: Int {
            session.indexRevision
        }

        public func setNotesStore(_ newStore: FolderStore?) {
            store = newStore
        }

        /// Recomputes the pinned and recent notes from the store's index.
        public func refresh() async {
            guard let store else {
                pinnedNotes = []
                recentNotes = []
                conflictNoteCount = 0
                rebuildWarnings()
                return
            }
            let summaries = await store.summaries()
            let sorted = summaries.sorted(by: Self.isNewer)
            pinnedNotes = Array(sorted.filter(\.isPinned).prefix(Self.pinnedNoteCount))
            recentNotes = Array(sorted.filter { !$0.isPinned }.prefix(Self.recentNoteCount))
            conflictNoteCount = summaries.count(where: \.isConflictNote)
            rebuildWarnings()
        }

        /// Applies the settings in effect.
        ///
        /// While the config file is not usable, `settings` are the last valid ones: their hotkey stays shown and
        /// their warnings are replaced by ``AppWarning/configInvalid``.
        public func setSettings(_ settings: UserSettings, isUsable: Bool) {
            isConfigInvalid = !isUsable
            settingsWarnings = isUsable ? settings.warnings : []
            hotkey = settings.hotkey
            rebuildWarnings()
        }

        public func setHotKeyProblem(_ problem: HotKeyProblem?) {
            hotKeyProblem = problem
            rebuildWarnings()
        }

        public func setControlServerError(_ error: ControlServerError?) {
            controlServerError = error
            rebuildWarnings()
        }

        // MARK: Private helpers

        private static func isNewer(_ lhs: NoteSummary, _ rhs: NoteSummary) -> Bool {
            if lhs.updated != rhs.updated {
                return lhs.updated > rhs.updated
            }
            return lhs.path < rhs.path
        }

        private func rebuildWarnings() {
            var result: [AppWarning] = []
            if isConfigInvalid {
                result.append(.configInvalid)
            }
            result += settingsWarnings.map(AppWarning.settings)
            if let hotkey, let hotKeyProblem {
                switch hotKeyProblem {
                case .unavailable:
                    result.append(.hotkeyUnavailable(hotkey))
                case .optionOnly:
                    result.append(.hotkeyOptionOnly(hotkey))
                }
            }
            if let controlServerError {
                result.append(.controlServer(controlServerError))
            }
            if conflictNoteCount > 0 {
                result.append(.conflictNotes(count: conflictNoteCount))
            }
            warnings = result
        }
    }
#endif
