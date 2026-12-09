#if os(macOS)
    /// Which directions of the note history have an entry to go to.
    public struct HistoryAvailability: Equatable, Sendable {
        public let canGoBack: Bool
        public let canGoForward: Bool

        public init(canGoBack: Bool, canGoForward: Bool) {
            self.canGoBack = canGoBack
            self.canGoForward = canGoForward
        }
    }
#endif
