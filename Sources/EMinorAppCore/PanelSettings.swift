#if os(macOS)
    import EMinorCore

    /// The settings the notes panel draws itself with.
    public struct PanelSettings: Equatable, Sendable {
        public let appearance: Appearance
        public let textFont: TextFont
        public let codeFont: CodeFont
        public let fontSize: Int
        public let hidesOnDeactivate: Bool
        public let isAlwaysOnTop: Bool
        public let hidesScrollBars: Bool
        public let inactiveOpacity: Int
        public let openNotesIn: NoteOpenMode
        public let showsFormatBar: Bool

        public init(
            appearance: Appearance,
            textFont: TextFont,
            codeFont: CodeFont,
            fontSize: Int,
            hidesOnDeactivate: Bool,
            isAlwaysOnTop: Bool,
            hidesScrollBars: Bool,
            inactiveOpacity: Int,
            openNotesIn: NoteOpenMode,
            showsFormatBar: Bool
        ) {
            self.appearance = appearance
            self.textFont = textFont
            self.codeFont = codeFont
            self.fontSize = fontSize
            self.hidesOnDeactivate = hidesOnDeactivate
            self.isAlwaysOnTop = isAlwaysOnTop
            self.hidesScrollBars = hidesScrollBars
            self.inactiveOpacity = inactiveOpacity
            self.openNotesIn = openNotesIn
            self.showsFormatBar = showsFormatBar
        }

        init(_ settings: UserSettings) {
            self.init(
                appearance: settings.appearance,
                textFont: settings.textFont,
                codeFont: settings.codeFont,
                fontSize: settings.fontSize,
                hidesOnDeactivate: settings.hidesOnDeactivate,
                isAlwaysOnTop: settings.isAlwaysOnTop,
                hidesScrollBars: settings.hidesScrollBars,
                inactiveOpacity: settings.inactiveOpacity,
                openNotesIn: settings.openNotesIn,
                showsFormatBar: settings.showsFormatBar
            )
        }
    }
#endif
