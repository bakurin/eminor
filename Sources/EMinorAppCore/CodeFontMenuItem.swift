#if os(macOS)
    import EMinorCore

    /// One entry of the Code font pop-up in Settings.
    public enum CodeFontMenuItem: Hashable, Sendable {
        case systemMonospaced
        case family(String)
        /// The configured family when no installed family has exactly this name
        case missingFamily(String)

        /// Whether this is a system entry rather than a font family
        public var isSystem: Bool {
            switch self {
            case .systemMonospaced: true
            case .family, .missingFamily: false
            }
        }

        public var font: CodeFont {
            switch self {
            case .systemMonospaced: .monospaced
            case .family(let name), .missingFamily(let name): .family(name)
            }
        }
    }
#endif
