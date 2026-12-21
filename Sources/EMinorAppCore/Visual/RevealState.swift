#if os(macOS)
    import EMinorCore
    import Foundation

    /// Which elements and blocks show their source, driven by what happens to the selection, the text and the
    /// markup.
    ///
    /// A cursor, or a selection that stays inside one element, reveals it. Nothing changes while a selection is
    /// being made, after `⌘A`, or while text is being composed, so the text does not move under the user.
    public struct RevealState: Equatable, Sendable {
        /// Where a change comes from, so the scroll rules act on the cursor and the mouse and not on typing.
        public enum Cause: Equatable, Sendable {
            case edit
            case cursor
            case mouse
        }

        /// How the selection moved.
        public enum Movement: Equatable, Sendable {
            /// A cursor key without `⇧`.
            case cursorKey
            /// A cursor key with `⇧`.
            case extendingKey
            /// `⌘A`.
            case selectAll
            /// A change the app made itself, such as restoring a position.
            case programmatic
        }

        /// What happened.
        public enum Event: Sendable {
            /// A note was shown. `isEmpty` is true for a new or empty note, which reveals from the start.
            case noteShown(isEmpty: Bool)
            /// The note on screen was replaced by a newer version of itself.
            case noteReloaded
            case mouseDown
            case mouseUp(selection: NSRange)
            case selectionChanged(NSRange, Movement)
            /// The text was edited and the selection is now `selection`.
            case edited(selection: NSRange)
            /// The marked range, or `nil` when there is none, the paragraph that holds it and the selection.
            case markedTextChanged(marked: NSRange?, paragraph: NSRange, selection: NSRange)
            /// A parse landed. `previous` is the model as it was just before, which answers for the text now.
            case markupLanded(previous: VisualModel)
            /// The text view gained or lost the keyboard focus, which changes nothing.
            case focusChanged
        }

        /// What an event changed.
        public struct Change: Equatable, Sendable {
            /// What made the reveal change.
            public let cause: Cause
            /// The identities that show their source now.
            public let revealed: Set<VisualID>
            /// The tables and code blocks that opened, whose height changes.
            public let openedBlocks: Set<VisualID>
            /// The tables and code blocks that closed.
            public let closedBlocks: Set<VisualID>
        }

        /// The identities that show their source.
        public private(set) var revealed: Set<VisualID> = []
        /// Whether revealing is on. A note that is opened reveals nothing until the first click, typing or cursor
        /// key.
        public private(set) var isEnabled: Bool
        /// Whether the selection is being made with the mouse.
        public private(set) var isSelectingWithMouse = false
        /// Whether the selection is being extended with `⇧` and the keys.
        public private(set) var isExtendingWithKeys = false
        /// Whether the whole note is selected with `⌘A`.
        public private(set) var holdsSelectAll = false
        /// The marked range while text is being composed.
        public private(set) var markedRange: NSRange?

        private var selection = NSRange(location: 0, length: 0)
        private var paragraph = NSRange(location: 0, length: 0)
        // What was revealed when the composition began, which stays revealed until it ends
        private var heldDuringComposition: Set<VisualID> = []

        /// A state for a note that was just shown with nothing revealed.
        public init(isEnabled: Bool = false) {
            self.isEnabled = isEnabled
        }

        /// Whether the revealed set is held still.
        public var isFrozen: Bool {
            isSelectingWithMouse || isExtendingWithKeys || holdsSelectAll || markedRange != nil
        }

        /// Applies an event and returns what changed, or `nil` when the revealed set stayed the same.
        public mutating func handle(_ event: Event, in model: VisualModel) -> Change? {
            switch event {
            case .noteShown(let isEmpty):
                isEnabled = isEmpty
                return reset(cause: .cursor)
            case .noteReloaded:
                return reset(cause: .edit)
            case .mouseDown:
                isEnabled = true
                isSelectingWithMouse = true
                isExtendingWithKeys = false
                holdsSelectAll = false
                return nil
            case .mouseUp(let newSelection):
                isSelectingWithMouse = false
                selection = newSelection
                return isFrozen ? nil : resolve(in: model, cause: .mouse)
            case .selectionChanged(let newSelection, let movement):
                selection = newSelection
                return select(movement, in: model)
            case .edited(let newSelection):
                isEnabled = true
                isExtendingWithKeys = false
                holdsSelectAll = false
                selection = newSelection
                return isFrozen ? nil : resolve(in: model, cause: .edit)
            case .markedTextChanged(let marked, let paragraphRange, let newSelection):
                selection = newSelection
                return compose(marked: marked, paragraph: paragraphRange, in: model)
            case .markupLanded(let previous):
                return land(previous: previous, in: model)
            case .focusChanged:
                return nil
            }
        }

        private mutating func select(_ movement: Movement, in model: VisualModel) -> Change? {
            switch movement {
            case .cursorKey:
                isEnabled = true
                isExtendingWithKeys = false
                holdsSelectAll = false
                return isFrozen ? nil : resolve(in: model, cause: .cursor)
            case .extendingKey:
                isEnabled = true
                isExtendingWithKeys = true
                return nil
            case .selectAll:
                holdsSelectAll = true
                return nil
            case .programmatic:
                return isFrozen ? nil : resolve(in: model, cause: .cursor)
            }
        }

        private mutating func compose(marked: NSRange?, paragraph paragraphRange: NSRange, in model: VisualModel)
            -> Change?
        {
            guard let marked, marked.length > 0 else {
                guard markedRange != nil else {
                    return nil
                }
                markedRange = nil
                heldDuringComposition = []
                return isFrozen ? nil : resolve(in: model, cause: .edit)
            }
            if markedRange == nil {
                heldDuringComposition = revealed
            }
            markedRange = marked
            paragraph = paragraphRange
            return apply(heldDuringComposition.union(model.targets(overlapping: paragraph).map(\.id)), cause: .edit)
        }

        private mutating func land(previous: VisualModel, in model: VisualModel) -> Change? {
            guard isEnabled else {
                return nil
            }
            if markedRange != nil {
                heldDuringComposition = found(again: heldDuringComposition, from: previous, in: model)
                return apply(heldDuringComposition.union(model.targets(overlapping: paragraph).map(\.id)), cause: .edit)
            }
            if isFrozen {
                return apply(found(again: revealed, from: previous, in: model), cause: .edit)
            }
            return resolve(in: model, cause: .edit)
        }

        private mutating func reset(cause: Cause) -> Change? {
            isSelectingWithMouse = false
            isExtendingWithKeys = false
            holdsSelectAll = false
            markedRange = nil
            heldDuringComposition = []
            return apply([], cause: cause)
        }

        private mutating func resolve(in model: VisualModel, cause: Cause) -> Change? {
            guard isEnabled else {
                return nil
            }
            return apply(Set(model.targets(revealedBy: selection).map(\.id)), cause: cause)
        }

        private mutating func apply(_ identities: Set<VisualID>, cause: Cause) -> Change? {
            guard identities != revealed else {
                return nil
            }
            let previous = revealed
            revealed = identities
            return Change(
                cause: cause,
                revealed: identities,
                openedBlocks: identities.subtracting(previous).filter(\.isBlock),
                closedBlocks: previous.subtracting(identities).filter(\.isBlock)
            )
        }

        // Identities number their siblings, so a new parse can give one of them to a different element. The held
        // elements are found again by where they are in the text now and what they are
        private func found(again identities: Set<VisualID>, from previous: VisualModel, in model: VisualModel)
            -> Set<VisualID>
        {
            var result: Set<VisualID> = []
            for old in previous.targets(withIdentities: identities) {
                let best = model.targets(near: old.range, family: old.family).max {
                    NSIntersectionRange($0.range, old.range).length < NSIntersectionRange($1.range, old.range).length
                }
                if let best, NSIntersectionRange(best.range, old.range).length > 0 || old.range.length == 0 {
                    result.insert(best.id)
                }
            }
            return result
        }
    }

    extension VisualID {
        fileprivate var isBlock: Bool {
            if case .block = self { true } else { false }
        }
    }
#endif
