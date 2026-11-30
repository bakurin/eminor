#if os(macOS)
    import EMinorCore
    import Observation

    /// Holds the installed fixed-pitch font families for the Font pop-up.
    @MainActor
    @Observable
    public final class EditorFontMenuModel {
        public private(set) var fixedPitchFamilies: [String] = []

        @ObservationIgnored private let loadFamilies: @Sendable () async -> [String]
        @ObservationIgnored private let isInstalled: (String) -> Bool
        @ObservationIgnored private var current: Task<Void, Never>?

        public init(loadFamilies: @escaping @Sendable () async -> [String], isInstalled: @escaping (String) -> Bool) {
            self.loadFamilies = loadFamilies
            self.isInstalled = isInstalled
        }

        /// The Font pop-up entries for `current`; a configured family that is not installed is marked missing.
        public func items(current: EditorFont) -> [EditorFontMenuItem] {
            var isCurrentInstalled = true
            if case .family(let name) = current {
                isCurrentInstalled = isInstalled(name)
            }
            return EditorFontMenu.items(
                current: current,
                isCurrentInstalled: isCurrentInstalled,
                fixedPitchFamilies: fixedPitchFamilies
            )
        }

        /// Starts a new load and cancels the one in flight; only the latest load publishes its result.
        /// The returned task finishes when this load does.
        @discardableResult
        public func refresh() -> Task<Void, Never> {
            current?.cancel()
            let load = loadFamilies
            let task = Task { [weak self] in
                let families = await load()
                guard !Task.isCancelled else {
                    return
                }
                self?.fixedPitchFamilies = families
            }
            current = task
            return task
        }
    }
#endif
