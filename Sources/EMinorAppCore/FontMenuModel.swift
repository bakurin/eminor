#if os(macOS)
    import EMinorCore
    import Observation

    /// Holds the installed font families for the Text font and Code font pop-ups.
    @MainActor
    @Observable
    public final class FontMenuModel {
        public private(set) var families = InstalledFontFamilies(all: [], fixedPitch: [])

        @ObservationIgnored private let loadFamilies: @Sendable () async -> InstalledFontFamilies
        @ObservationIgnored private let isInstalled: (String) -> Bool
        @ObservationIgnored private var current: Task<Void, Never>?

        public init(
            loadFamilies: @escaping @Sendable () async -> InstalledFontFamilies,
            isInstalled: @escaping (String) -> Bool
        ) {
            self.loadFamilies = loadFamilies
            self.isInstalled = isInstalled
        }

        /// The Text font pop-up entries for `current`; a configured family that is not installed is marked missing.
        public func textItems(current: TextFont) -> [TextFontMenuItem] {
            let isCurrentInstalled = isInstalled(family: current.familyName)
            return FontMenu.textItems(current: current, isCurrentInstalled: isCurrentInstalled, families: families.all)
        }

        /// The Code font pop-up entries for `current`; a configured family that is not installed is marked missing.
        public func codeItems(current: CodeFont) -> [CodeFontMenuItem] {
            let isCurrentInstalled = isInstalled(family: current.familyName)
            return FontMenu.codeItems(
                current: current,
                isCurrentInstalled: isCurrentInstalled,
                fixedPitchFamilies: families.fixedPitch
            )
        }

        /// Starts a new load and cancels the one in flight; only the latest load publishes its result.
        /// The returned task finishes when this load does.
        @discardableResult
        public func refresh() -> Task<Void, Never> {
            current?.cancel()
            let load = loadFamilies
            let task = Task { [weak self] in
                let loaded = await load()
                guard !Task.isCancelled else {
                    return
                }
                self?.families = loaded
            }
            current = task
            return task
        }

        private func isInstalled(family: String?) -> Bool {
            family.map(isInstalled) ?? true
        }
    }
#endif
