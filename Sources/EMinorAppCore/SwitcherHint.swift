#if os(macOS)
    /// A key hint shown in the switcher's hint bar. Display text is the app's concern.
    public enum SwitcherHint: Equatable, Sendable {
        case open
        case editTags
        case togglePin(isPinned: Bool)
        case moveToTrash
        case close
        case create(title: String)
        case save
        case cancel

        /// The hints for the switcher's current state, in display order: fixed keys first and the create hint last,
        /// so truncating the tail cuts the long title rather than the keys.
        ///
        /// `isSelectedPinned` is the pin state of the selected row, which decides between Pin and Unpin. The pin hint
        /// shows with any results, even when the selected row cannot be pinned.
        public static func hints(
            isEditingTags: Bool,
            hasResults: Bool,
            createTitle: String?,
            isSelectedPinned: Bool
        ) -> [SwitcherHint] {
            if isEditingTags {
                return [.save, .cancel]
            }
            var hints: [SwitcherHint] = []
            if hasResults {
                hints += [.open, .editTags, .togglePin(isPinned: isSelectedPinned), .moveToTrash]
            }
            hints.append(.close)
            if let createTitle {
                hints.append(.create(title: createTitle))
            }
            return hints
        }
    }
#endif
