#if os(macOS)
    import EMinorCore
    import Foundation

    /// Decides whether the rules that edit hidden markers act on an edit.
    public struct EditRuleGate: Equatable, Sendable {
        /// What is going on around an edit.
        public struct Circumstances: Equatable, Sendable {
            /// The undo manager is undoing or redoing, and AppKit may route that through the edit hooks.
            public var isUndoingOrRedoing: Bool
            /// Text is marked, so a composition is in progress.
            public var hasMarkedText: Bool
            /// The app makes the edit itself, as a checkbox toggle or the replacement of a rule.
            public var isAppEdit: Bool

            /// Circumstances in which no rule acts are all `false`.
            public init(isUndoingOrRedoing: Bool = false, hasMarkedText: Bool = false, isAppEdit: Bool = false) {
                self.isUndoingOrRedoing = isUndoingOrRedoing
                self.hasMarkedText = hasMarkedText
                self.isAppEdit = isAppEdit
            }

            fileprivate var standsDown: Bool { isUndoingOrRedoing || hasMarkedText || isAppEdit }
        }

        /// Which rules act on an edit.
        public struct Decision: Equatable, Sendable {
            /// Keeping and removing the pairs of markers that Visual hides.
            public let appliesPairRules: Bool
            /// Backspace at the start of an item's text removes the whole marker.
            public let appliesItemMarkerBackspace: Bool
        }

        /// The mode the gate decides for.
        public let mode: NoteOpenMode

        /// A gate for the rules of `mode`.
        public init(mode: NoteOpenMode) {
            self.mode = mode
        }

        /// The rules that act on an edit of a kind.
        public func decision(for kind: EditKind, circumstances: Circumstances = Circumstances()) -> Decision {
            guard !circumstances.standsDown else {
                return Decision(appliesPairRules: false, appliesItemMarkerBackspace: false)
            }
            switch kind {
            case .typing, .cut, .paste:
                return Decision(appliesPairRules: mode == .visual, appliesItemMarkerBackspace: false)
            case .delete:
                return Decision(appliesPairRules: mode == .visual, appliesItemMarkerBackspace: true)
            }
        }
    }
#endif
