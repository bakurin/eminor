#if os(macOS)
    import EMinorCore

    /// A mouse-down in the editor, reduced to what click handling decides on.
    public struct ClickEvent: Equatable, Sendable {
        public let clickCount: Int
        public let modifiers: Set<Shortcut.Modifier>

        public init(clickCount: Int, modifiers: Set<Shortcut.Modifier> = []) {
            self.clickCount = clickCount
            self.modifiers = modifiers
        }
    }
#endif
