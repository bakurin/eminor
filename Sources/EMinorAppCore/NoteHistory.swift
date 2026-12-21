#if os(macOS)
    import EMinorCore

    /// The notes the user has left, for going back and forward; in memory only.
    ///
    /// Each direction keeps at most ``capacity`` entries and drops the oldest beyond that.
    public struct NoteHistory: Equatable, Sendable {
        public static let capacity = 100

        /// How a note is identified: by its frontmatter `id`, or by path when the file has no `id` of its own.
        public enum Key: Hashable, Sendable {
            case id(NoteID)
            case path(NotePath)
        }

        public struct Entry: Equatable, Sendable {
            public let key: Key
            /// `nil` for a placeholder, which has no mode, so the note opens by the setting on return
            public let mode: NoteOpenMode?
            /// `nil` for a placeholder, which has no text
            public let position: NotePosition?

            public init(key: Key, mode: NoteOpenMode?, position: NotePosition?) {
                self.key = key
                self.mode = mode
                self.position = position
            }
        }

        public enum Direction: Sendable {
            case back
            case forward
        }

        private var backStack: [Entry] = []
        private var forwardStack: [Entry] = []

        public var availability: HistoryAvailability {
            HistoryAvailability(canGoBack: !backStack.isEmpty, canGoForward: !forwardStack.isEmpty)
        }

        public init() {}

        /// Pushes `entry` onto a stack, replacing the top entry when it is the same note.
        ///
        /// A new visit passes `clearingForward` so that going forward is no longer possible.
        public mutating func record(_ entry: Entry, onto direction: Direction, clearingForward: Bool = false) {
            if clearingForward {
                forwardStack.removeAll()
            }
            push(entry, onto: direction)
        }

        /// Removes and returns the most recent entry of a stack; ``record(_:onto:clearingForward:)`` returns it when the move
        /// does not happen.
        public mutating func take(_ direction: Direction) -> Entry? {
            switch direction {
            case .back:
                backStack.popLast()
            case .forward:
                forwardStack.popLast()
            }
        }

        /// Drops every entry of the note from both stacks.
        public mutating func remove(_ key: Key) {
            backStack.removeAll { $0.key == key }
            forwardStack.removeAll { $0.key == key }
        }

        public mutating func clear() {
            backStack.removeAll()
            forwardStack.removeAll()
        }

        private mutating func push(_ entry: Entry, onto direction: Direction) {
            switch direction {
            case .back:
                Self.push(entry, onto: &backStack)
            case .forward:
                Self.push(entry, onto: &forwardStack)
            }
        }

        private static func push(_ entry: Entry, onto stack: inout [Entry]) {
            if stack.last?.key == entry.key {
                stack.removeLast()
            }
            stack.append(entry)
            if stack.count > capacity {
                stack.removeFirst(stack.count - capacity)
            }
        }
    }
#endif
