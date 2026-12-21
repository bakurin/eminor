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
            /// The pair rules would change the edit, as with a selection that holds a hidden marker. The key rules
            /// stand aside, so the pair rules keep the pair.
            public var pairRulesChangeEdit: Bool

            /// Circumstances in which no rule acts are all `false`.
            public init(
                isUndoingOrRedoing: Bool = false,
                hasMarkedText: Bool = false,
                isAppEdit: Bool = false,
                pairRulesChangeEdit: Bool = false
            ) {
                self.isUndoingOrRedoing = isUndoingOrRedoing
                self.hasMarkedText = hasMarkedText
                self.isAppEdit = isAppEdit
                self.pairRulesChangeEdit = pairRulesChangeEdit
            }

            fileprivate var standsDown: Bool { isUndoingOrRedoing || hasMarkedText || isAppEdit }
        }

        /// Which rules act on an edit.
        public struct Decision: Equatable, Sendable {
            /// Keeping and removing the pairs of markers that Visual hides.
            public let appliesPairRules: Bool
            /// Backspace at the start of an item's text removes the whole marker.
            public let appliesItemMarkerBackspace: Bool
            /// Return, Tab and the other keys with list, quote and table rules, in both modes.
            public let appliesKeyRules: Bool

            init(appliesPairRules: Bool, appliesItemMarkerBackspace: Bool, appliesKeyRules: Bool = false) {
                self.appliesPairRules = appliesPairRules
                self.appliesItemMarkerBackspace = appliesItemMarkerBackspace
                self.appliesKeyRules = appliesKeyRules
            }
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
                return Decision(
                    appliesPairRules: mode == .visual,
                    appliesItemMarkerBackspace: false,
                    appliesKeyRules: kind == .typing && !circumstances.pairRulesChangeEdit
                )
            case .delete:
                return Decision(appliesPairRules: mode == .visual, appliesItemMarkerBackspace: true)
            }
        }

        /// Whether a formatting command may run. A composition in progress holds the text, so nothing acts then.
        public func allowsFormatCommands(circumstances: Circumstances = Circumstances()) -> Bool {
            !circumstances.hasMarkedText
        }

        /// Whether a typed `/` may open the slash menu. Never while a composition is in progress, while undoing or
        /// redoing, or for the app's own edits; the caller asks only for a typed `/`.
        public func allowsSlashMenu(circumstances: Circumstances = Circumstances()) -> Bool {
            !circumstances.standsDown
        }
    }
#endif
