#if os(macOS)
    import EMinorCore
    import Foundation

    /// What Visual knows about the text now: the last parse, the edits made since the text it was built from, and
    /// the one answer to "how is this character shown" that the display, copy, accessibility and the editing rules
    /// share.
    ///
    /// The model follows the text through the storage's edit hook (`textDidChange`). Each edit advances the
    /// generation and is logged as the range the storage reports and the change in length, so a lookup applies the
    /// log instead of the note being parsed again. A range that an edit touches, or touches the edge of, shows its
    /// source until a parse covers it.
    ///
    /// A note is replaced in one of two ways. A replacement the caller declares (`beginReplacement()`,
    /// `endReplacement()`) after `install(_:forGeneration:)` leaves the installed model current; an undeclared
    /// whole-text replacement drops the model, so no answer comes from the old text.
    public struct VisualModel: Sendable {
        struct Base: Sendable {
            let styling: MarkdownStyling
            let generation: Int
            let index: VisualMarkupIndex
            // Tells two models built from one parse apart from two parses of equal text
            let token: Int

            var length: Int { styling.runs.last.map { NSMaxRange($0.range) } ?? 0 }
        }

        private struct LoggedEdit: Sendable {
            let generation: Int
            let editedRange: NSRange
            let changeInLength: Int
        }

        /// The number of the text now; every edit the storage reports advances it by one.
        public private(set) var generation: Int
        private(set) var base: Base?
        private(set) var changes = VisualEditChanges()
        private var log: [LoggedEdit] = []
        private var floor: Int
        private var pending: Base?
        private var isReplacing = false
        private var tokenCount = 0

        /// An empty model for a text of `generation`. It answers nothing until a styling is installed or accepted.
        public init(generation: Int = 0) {
            self.generation = generation
            self.floor = generation
        }

        /// The last parse the model accepted, which describes the text as it was at its own generation.
        public var styling: MarkdownStyling? { base?.styling }

        /// Whether the model has a parse and no edit has been made since the text it describes.
        public var isCurrent: Bool { base != nil && changes.isEmpty }

        /// The length of the text now in UTF-16 units, when the model has a parse.
        public var length: Int? { base.map { $0.length + changes.lengthDelta } }

        /// Stores the styling of a text for the generation it has or is about to reach, and rejects every parse
        /// older than it.
        ///
        /// A styling for the generation of the text now becomes the model at once, as after a synchronous styling.
        /// A styling for a later generation waits for the replacement that brings the text to it, which the caller
        /// brackets with `beginReplacement()` and `endReplacement()`. A styling for an older generation is ignored.
        public mutating func install(_ styling: MarkdownStyling, forGeneration target: Int) {
            if target == generation {
                base = makeBase(styling, generation: target)
                changes = VisualEditChanges()
                log = []
                pending = nil
                floor = target
            } else if target > generation {
                pending = makeBase(styling, generation: target)
                floor = target
            }
        }

        /// Starts a replacement of the whole text that the caller declared. Edits reported until
        /// `endReplacement()` advance the generation without being logged.
        public mutating func beginReplacement() {
            isReplacing = true
        }

        /// Ends a declared replacement.
        public mutating func endReplacement() {
            isReplacing = false
        }

        /// Records an edit of the text, as the storage reports it: the edited range in the text after the edit,
        /// the change in length, and the length after it. Attribute changes are not edits and are never reported.
        ///
        /// An edit that covers the whole text drops the model unless a declared replacement installed one for the
        /// generation the edit reaches.
        public mutating func textDidChange(editedRange: NSRange, changeInLength: Int, newLength: Int) {
            generation += 1
            if isReplacing {
                if let pending, pending.generation == generation {
                    base = pending
                    changes = VisualEditChanges()
                    log = []
                    self.pending = nil
                    floor = generation
                } else {
                    drop()
                }
                return
            }
            if editedRange.location == 0, editedRange.length == newLength {
                drop()
                return
            }
            log.append(LoggedEdit(generation: generation, editedRange: editedRange, changeInLength: changeInLength))
            changes.append(editedRange: editedRange, changeInLength: changeInLength)
        }

        /// Takes a finished parse of the text as it was at `parseGeneration`, and replays the edits made since.
        ///
        /// A parse older than the model, than the last replacement or than a styling installed for it is rejected,
        /// as is one for a generation the text has not reached. Returns whether the parse was taken.
        @discardableResult
        public mutating func accept(_ styling: MarkdownStyling, generation parseGeneration: Int) -> Bool {
            guard parseGeneration <= generation, parseGeneration >= floor, parseGeneration >= (base?.generation ?? 0)
            else {
                return false
            }
            log.removeAll { $0.generation <= parseGeneration }
            changes = VisualEditChanges(edits: log.map { ($0.editedRange, $0.changeInLength) })
            base = makeBase(styling, generation: parseGeneration)
            return true
        }

        /// How the character at a UTF-16 offset of the text now is shown, given the identities that show their
        /// source. Text an edit inserted, a range an edit touches and an offset the model knows nothing about are
        /// `.shown`.
        public func state(at offset: Int, revealed: Set<VisualID> = []) -> CharacterState {
            guard let base, let baseOffset = changes.baseOffset(forCurrent: offset),
                let index = base.styling.display.segmentIndex(containing: baseOffset)
            else {
                return .shown
            }
            let segment = base.styling.display.segments[index]
            if revealed.contains(segment.owner) || changes.touches(base: segment.range) {
                return .shown
            }
            return Self.state(segment.state, movedBy: changes.shift(beforeBase: segment.range.location))
        }

        // A checkbox symbol carries where its brackets are, which an edit before it moves
        static func state(_ state: CharacterState, movedBy delta: Int) -> CharacterState {
            guard delta != 0, case let .replaced(.checkbox(checkbox)) = state else {
                return state
            }
            let range = NSRange(location: checkbox.range.location + delta, length: checkbox.range.length)
            return .replaced(.checkbox(TaskCheckbox(range: range, isChecked: checkbox.isChecked)))
        }

        private mutating func makeBase(_ styling: MarkdownStyling, generation: Int) -> Base {
            tokenCount += 1
            return Base(
                styling: styling,
                generation: generation,
                index: VisualMarkupIndex(markup: styling.visual),
                token: tokenCount
            )
        }

        private mutating func drop() {
            base = nil
            pending = nil
            changes = VisualEditChanges()
            log = []
            floor = generation
        }
    }
#endif
