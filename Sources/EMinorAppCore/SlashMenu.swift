#if os(macOS)
    import EMinorCore
    import Foundation

    /// The state of an open slash menu: the range of the `/` and what was typed after it, the listed items and the
    /// selection. The editor feeds it every edit and the caret's position, and acts on what its keys answer.
    public struct SlashMenu: Sendable {
        /// A menu item: the command and its title.
        public struct Item: Equatable, Sendable {
            public let command: SlashCommand
            public let title: String

            public init(command: SlashCommand, title: String) {
                self.command = command
                self.title = title
            }
        }

        /// A key the menu may receive.
        public enum Key: Equatable, Sendable {
            case up
            case down
            case returnKey
            case tab
            case escape
            /// Any other command, as `⇧Return` or `⇧Tab`.
            case otherCommand
        }

        /// What the editor does after a key.
        public enum Action: Equatable, Sendable {
            /// Run the command on the trigger range; the menu is closed.
            case choose(SlashCommand, trigger: NSRange)
            /// The menu is closed and the key is consumed.
            case close
            /// The menu is closed and the key acts as it would without a menu.
            case closeAndPassThrough
            /// The menu consumed the key and stays open.
            case handled
        }

        /// Whether the menu is open. A closed menu stays closed.
        public private(set) var isOpen = true
        /// The UTF-16 range of the `/` and the filter typed after it.
        public private(set) var triggerRange: NSRange
        /// What was typed after the `/`.
        public private(set) var filter = ""
        /// The listed items, best match first while there is a filter, in the menu's order otherwise.
        public private(set) var items: [Item]
        /// The index in `items` of the selected one; none when the menu opens and after the filter is emptied.
        public private(set) var selectedIndex: Int?

        private let allItems: [Item]
        private let ranking: TitleRanking

        /// An open menu for the `/` at the UTF-16 offset `anchor`, listing `items`.
        public init(slashAt anchor: Int, items: [Item]) {
            triggerRange = NSRange(location: anchor, length: 1)
            allItems = items
            self.items = items
            ranking = TitleRanking(items.map(\.title))
        }

        /// The selected item.
        public var selectedItem: Item? {
            selectedIndex.map { items[$0] }
        }

        /// Follows an edit of the text: `range` is replaced by text of `replacementLength` UTF-16 units. Returns
        /// `false` when the edit closes the menu: it inserts at or covers the `/`, or reaches past the trigger range.
        /// The filter itself is read by `update(selection:text:)`.
        @discardableResult
        public mutating func apply(edit range: NSRange, replacementLength: Int) -> Bool {
            guard isOpen else {
                return false
            }
            let anchor = triggerRange.location
            let lower = range.location
            let upper = NSMaxRange(range)
            let delta = replacementLength - range.length
            if upper < anchor || (upper == anchor && lower < anchor) {
                triggerRange.location += delta
                return true
            }
            guard lower > anchor, upper <= triggerRange.upperBound else {
                return close()
            }
            triggerRange.length += delta
            return true
        }

        /// Reads the filter from `text` and closes the menu when the selection is not a caret inside the filter,
        /// the filter starts with a space or holds a line break, or nothing matches it. Returns whether it is open.
        @discardableResult
        public mutating func update(selection: NSRange, text: NSString) -> Bool {
            guard isOpen else {
                return false
            }
            let anchor = triggerRange.location
            let end = triggerRange.upperBound
            guard selection.length == 0, selection.location > anchor, selection.location <= end, end <= text.length,
                text.character(at: anchor) == SlashTrigger.slash
            else {
                return close()
            }
            let typed = text.substring(with: NSRange(location: anchor + 1, length: end - anchor - 1))
            guard !typed.hasPrefix(" "), !typed.unicodeScalars.contains(where: { Self.lineBreaks.contains($0) }) else {
                return close()
            }
            guard typed != filter else {
                return true
            }
            filter = typed
            if typed.isEmpty {
                items = allItems
                selectedIndex = nil
                return true
            }
            let ranked = ranking.rank(typed)
            guard !ranked.isEmpty else {
                return close()
            }
            items = ranked.map { allItems[$0] }
            selectedIndex = 0
            return true
        }

        /// What a key does: `↑` and `↓` move the selection and wrap; `Return` and `Tab` choose the selected item, or
        /// close and pass on without one; `Esc` closes and is consumed; any other command closes and passes on.
        public mutating func handle(_ key: Key) -> Action {
            guard isOpen else {
                return .closeAndPassThrough
            }
            switch key {
            case .up:
                move(by: -1)
                return .handled
            case .down:
                move(by: 1)
                return .handled
            case .returnKey, .tab:
                close()
                guard let item = selectedItem else {
                    return .closeAndPassThrough
                }
                return .choose(item.command, trigger: triggerRange)
            case .escape:
                close()
                return .close
            case .otherCommand:
                close()
                return .closeAndPassThrough
            }
        }

        private mutating func move(by step: Int) {
            guard !items.isEmpty else {
                return
            }
            guard let current = selectedIndex else {
                selectedIndex = step > 0 ? 0 : items.count - 1
                return
            }
            selectedIndex = (current + step + items.count) % items.count
        }

        @discardableResult
        private mutating func close() -> Bool {
            isOpen = false
            return false
        }

        private static let lineBreaks: Set<Unicode.Scalar> = ["\n", "\r"]
    }
#endif
