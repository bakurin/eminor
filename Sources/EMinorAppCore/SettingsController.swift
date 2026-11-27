#if os(macOS)
    import EMinorCore
    import EMinorCoreApple
    import Foundation
    import Observation

    /// The settings in effect and the rules for applying changes of the config file.
    ///
    /// Reloads run on one serial chain, so two of them never overlap. File access happens off the main actor.
    @MainActor
    @Observable
    public final class SettingsController {
        private static let debounce = Duration.milliseconds(250)

        /// The last valid settings; the defaults before the first valid read.
        public internal(set) var settings: UserSettings
        public internal(set) var access = ConfigAccess.editable
        public internal(set) var folderNotice: FolderNotice?
        public internal(set) var isRecordingShortcut = false

        @ObservationIgnored let configStore: ConfigStore
        @ObservationIgnored let homeDirectory: URL
        @ObservationIgnored let clock: any Clock<Duration>
        @ObservationIgnored let applier: any SettingsApplying
        @ObservationIgnored let menuModel: MenuModel
        @ObservationIgnored var lastFileSettings: UserSettings?
        @ObservationIgnored var folderInUse: URL?
        // Double optionals: the outer nil means nothing was applied yet, the inner nil means "no shortcut" or "no folder"
        @ObservationIgnored var appliedHotKey: Shortcut??
        @ObservationIgnored var appliedFolder: URL??
        @ObservationIgnored var isFolderChoiceAvailable: Bool?
        @ObservationIgnored var chainTail: Task<Void, Never>?
        @ObservationIgnored var chainVersion = 0
        @ObservationIgnored var watchTask: Task<Void, Never>?
        @ObservationIgnored var debounceTask: Task<Void, Never>?
        @ObservationIgnored private(set) var receivedChangeCount = 0

        public init(
            configStore: ConfigStore,
            homeDirectory: URL,
            clock: any Clock<Duration>,
            applier: some SettingsApplying,
            menuModel: MenuModel,
            session: EditorSession
        ) {
            self.configStore = configStore
            self.homeDirectory = homeDirectory
            self.clock = clock
            self.applier = applier
            self.menuModel = menuModel
            settings = UserSettings(file: ConfigFile(), homeDirectory: homeDirectory)
            session.onNoteSaved = { [weak self] in
                self?.noteWasSaved()
            }
        }

        // MARK: Public API

        /// Applies the config file once, then again after each change reported by `changes`.
        ///
        /// A burst of changes within 250 ms causes one reload.
        public func start(changes: AsyncStream<Void>) async {
            await reload()
            watchTask?.cancel()
            watchTask = Task { [weak self] in
                for await _ in changes {
                    guard let self else {
                        return
                    }
                    self.scheduleReload(on: self.clock)
                }
            }
        }

        /// Stops following the change stream.
        public func stop() {
            watchTask?.cancel()
            watchTask = nil
            debounceTask?.cancel()
            debounceTask = nil
        }

        /// Reads the config file and applies what differs from the last valid file.
        public func reload() async {
            await enqueue { await self.reloadStep() }.value
        }

        /// Creates the config file when it is missing, so that opening it in an editor shows a document.
        ///
        /// - Returns: The config file's URL.
        public func prepareConfigFileForOpening() async throws(ConfigError) -> URL {
            let store = configStore
            let result = await enqueue { await Self.createIfMissing(store) }.value
            try result.get()
            return store.fileURL
        }

        // Resolves when the operation chain is empty
        func waitUntilIdle() async {
            while true {
                let version = chainVersion
                await chainTail?.value
                if version == chainVersion {
                    return
                }
            }
        }

        // MARK: Reload

        private func scheduleReload<ClockType: Clock<Duration>>(on clock: ClockType) {
            // The deadline is taken now, not when the task starts, so time advanced in between still counts
            let deadline = clock.now.advanced(by: Self.debounce)
            debounceTask?.cancel()
            debounceTask = Task { [weak self] in
                do {
                    try await clock.sleep(until: deadline, tolerance: nil)
                } catch {
                    return
                }
                self?.enqueue { await self?.reloadStep() }
            }
            receivedChangeCount += 1
        }

        private func reloadStep() async {
            switch await Self.load(configStore) {
            case .success(let file):
                let new = UserSettings(file: file ?? ConfigFile(), homeDirectory: homeDirectory)
                await apply(new, access: new.isReadOnly ? .readOnly : .editable)
            case .failure(let error):
                await handleUnusable(Self.problem(for: error))
            }
        }

        func handleUnusable(_ problem: ConfigProblem) async {
            if lastFileSettings == nil {
                await apply(UserSettings(file: ConfigFile(), homeDirectory: homeDirectory), access: .unusable(problem))
                return
            }
            access = .unusable(problem)
            menuModel.setSettings(settings, isUsable: false)
            updateFolderChoice()
        }

        // Applies what differs from the last file seen; everything at launch
        func apply(_ new: UserSettings, access newAccess: ConfigAccess) async {
            let previous = lastFileSettings
            let panelSettings = PanelSettings(new)
            if previous.map({ PanelSettings($0) }) != panelSettings {
                applier.applyPanelSettings(panelSettings)
            }
            if !isRecordingShortcut, appliedHotKey != .some(new.hotkey) {
                _ = applier.registerHotKey(new.hotkey)
            }
            let folder = new.notesDirectory
            if appliedFolder == nil || Self.path(of: appliedFolder ?? nil) != Self.path(of: folder) {
                if appliedFolder != nil, Self.path(of: folder) == Self.path(of: folderInUse) {
                    folderNotice = nil
                } else {
                    await switchFolder(to: folder)
                }
            }
            appliedHotKey = .some(new.hotkey)
            appliedFolder = .some(folder)
            settings = new
            lastFileSettings = new
            access = newAccess
            menuModel.setSettings(new, isUsable: !newAccess.isUnusable)
            updateFolderChoice()
        }

        // A save is the moment a refused switch can succeed. The pending folder is read when the retry runs, so a save
        // made while leaving the note during a switch does not retry a folder that was just switched to
        private func noteWasSaved() {
            enqueue {
                guard case .switchPending(let target) = self.folderNotice else {
                    return
                }
                await self.switchFolder(to: target)
            }
        }

        // MARK: Writes

        func updateFolderChoice() {
            let isAvailable = access == .editable
            guard isFolderChoiceAvailable != isAvailable else {
                return
            }
            isFolderChoiceAvailable = isAvailable
            applier.setFolderChoiceAvailable(isAvailable)
        }

        // MARK: Helpers

        static func path(of directory: URL?) -> String? {
            directory?.standardizedFileURL.path(percentEncoded: false)
        }

        static func problem(for error: ConfigError) -> ConfigProblem {
            switch error {
            case .readFailed, .writeFailed:
                .unreadable
            case .invalidJSON, .notAnObject, .newerVersion:
                .invalid
            }
        }

        @concurrent
        static func load(_ store: ConfigStore) async -> Result<ConfigFile?, ConfigError> {
            Result(catching: { () throws(ConfigError) in try store.load() })
        }

        @concurrent
        static func createIfMissing(_ store: ConfigStore) async -> Result<Void, ConfigError> {
            Result(catching: { () throws(ConfigError) in try store.createIfMissing() }).map { _ in }
        }

        enum WriteFailure: Error {
            case config(ConfigError)
            case invalidValue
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
    }

    extension ConfigAccess {
        fileprivate var isUnusable: Bool {
            if case .unusable = self {
                return true
            }
            return false
        }
    }
#endif
