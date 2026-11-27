#if os(macOS)
    import EMinorCore

    /// The settings the notes panel draws itself with.
    public struct PanelSettings: Equatable, Sendable {
        public let appearance: Appearance
        public let editorFont: EditorFont
        public let fontSize: Int
        public let hidesOnDeactivate: Bool

        public init(appearance: Appearance, editorFont: EditorFont, fontSize: Int, hidesOnDeactivate: Bool) {
            self.appearance = appearance
            self.editorFont = editorFont
            self.fontSize = fontSize
            self.hidesOnDeactivate = hidesOnDeactivate
        }

        init(_ settings: UserSettings) {
            self.init(
                appearance: settings.appearance,
                editorFont: settings.editorFont,
                fontSize: settings.fontSize,
                hidesOnDeactivate: settings.hidesOnDeactivate
            )
        }
    }
#endif
