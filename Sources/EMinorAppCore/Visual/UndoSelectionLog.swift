#if os(macOS)
    import EMinorCore
    import Foundation

    /// The selection before and after each undo group, so undo and redo can put the selection back.
    ///
    /// AppKit restores no selection after an undo or a redo. The log mirrors the undo manager's groups: one record per
    /// group, holding the selection and the net change in length, never any text. A group that the log cannot match
    /// with the change the undo manager made clears the log, so a stale record never moves the selection.
    public struct UndoSelectionLog: Sendable {
        /// An edit that the text view made and reported.
        public struct Edit: Equatable, Sendable {
            /// How the edit came about. `nil` for an edit that is its own group, such as a rule's rewrite or a toggle.
            public var kind: EditKind?
            public var selectionBefore: NSRange
            public var selectionAfter: NSRange
            public var changeInLength: Int

            public init(kind: EditKind?, selectionBefore: NSRange, selectionAfter: NSRange, changeInLength: Int) {
                self.kind = kind
                self.selectionBefore = selectionBefore
                self.selectionAfter = selectionAfter
                self.changeInLength = changeInLength
            }
        }

        private let limit: Int
        private var undoRecords: [Edit] = []
        private var redoRecords: [Edit] = []
        private var canJoin = false

        /// A log that keeps at most `limit` groups, dropping the oldest.
        public init(limit: Int = 1000) {
            self.limit = max(1, limit)
        }

        /// Logs an edit made outside undo and redo. Typing and deleting runs that continue where the last one ended
        /// share a group, as the text view coalesces them.
        public mutating func record(_ edit: Edit) {
            redoRecords.removeAll()
            if canJoin, let kind = edit.kind, var last = undoRecords.last, last.kind == kind,
                last.selectionAfter == edit.selectionBefore
            {
                last.selectionAfter = edit.selectionAfter
                last.changeInLength += edit.changeInLength
                undoRecords[undoRecords.count - 1] = last
            } else {
                undoRecords.append(edit)
                if undoRecords.count > limit {
                    undoRecords.removeFirst(undoRecords.count - limit)
                }
            }
            canJoin = edit.kind != nil
        }

        /// The next edit starts a group of its own.
        public mutating func breakCoalescing() {
            canJoin = false
        }

        /// Forgets every group, as when the undo history is cleared.
        public mutating func reset() {
            undoRecords.removeAll()
            redoRecords.removeAll()
            canJoin = false
        }

        /// The selection to set after an undo that changed the text length by `changeInLength`, or `nil` when no group
        /// matches.
        public mutating func undone(changeInLength: Int) -> NSRange? {
            canJoin = false
            guard let record = undoRecords.popLast() else {
                return nil
            }
            guard record.changeInLength == -changeInLength else {
                reset()
                return nil
            }
            redoRecords.append(record)
            return record.selectionBefore
        }

        /// The selection to set after a redo that changed the text length by `changeInLength`, or `nil` when no group
        /// matches.
        public mutating func redone(changeInLength: Int) -> NSRange? {
            canJoin = false
            guard let record = redoRecords.popLast() else {
                return nil
            }
            guard record.changeInLength == changeInLength else {
                reset()
                return nil
            }
            undoRecords.append(record)
            return record.selectionAfter
        }
    }
#endif
