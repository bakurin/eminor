#if os(macOS)
    import EMinorCore
    import Foundation

    /// Decides when and how a styling is written into the editor's text storage.
    public enum StylingApplication {
        /// Whether a styling may be written now.
        ///
        /// A styling made for older text, a text under composition and runs that do not end exactly at the end of
        /// the storage are all skipped; an attribute call outside the storage raises an Objective-C exception.
        public static func canApply(
            generation: Int,
            current: Int,
            hasMarkedText: Bool,
            runsEnd: Int,
            storageLength: Int
        ) -> Bool {
            generation == current && !hasMarkedText && runsEnd == storageLength
        }

        /// The kinds typed text inherits at `caret`: those of the character before it, none at the start.
        public static func typingKinds(runs: [StyleRun], caret: Int) -> SpanKinds {
            guard caret > 0 else {
                return []
            }
            return runs.first { NSLocationInRange(caret - 1, $0.range) }?.kinds ?? []
        }
    }
#endif
