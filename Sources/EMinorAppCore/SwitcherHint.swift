#if os(macOS)
    /// A key hint shown in the switcher's hint bar. Display text is the app's concern.
    public enum SwitcherHint: Equatable, Sendable {
        case open
        case editTags
        case moveToTrash
        case close
        case create(title: String)
        case save
        case cancel

        /// The hints for the switcher's current state, in display order: fixed keys first and the create hint last,
        /// so truncating the tail cuts the long title rather than the keys.
        public static func hints(isEditingTags: Bool, hasResults: Bool, createTitle: String?) -> [SwitcherHint] {
            if isEditingTags {
                return [.save, .cancel]
            }
            var hints: [SwitcherHint] = []
            if hasResults {
                hints += [.open, .editTags, .moveToTrash]
            }
            hints.append(.close)
            if let createTitle {
                hints.append(.create(title: createTitle))
            }
            return hints
        }
    }
#endif
