#if os(macOS)
    import EMinorCore
    import Foundation

    /// One entry of the Font pop-up in Settings.
    public enum EditorFontMenuItem: Hashable, Sendable {
        case systemMonospaced
        case systemProportional
        case family(String)
        /// The configured family when no installed family has exactly this name
        case missingFamily(String)

        public var font: EditorFont {
            switch self {
            case .systemMonospaced: .monospaced
            case .systemProportional: .proportional
            case .family(let name), .missingFamily(let name): .family(name)
            }
        }
    }

    /// Decides what the Font pop-up lists.
    public enum EditorFontMenu {
        /// The two system entries, then the fixed-pitch families sorted by name ignoring case.
        ///
        /// The configured family is always listed so the pop-up has a selection: it is added when it is not
        /// fixed-pitch, and marked `.missingFamily` when `isCurrentInstalled` is `false`. `isCurrentInstalled` is
        /// ignored when the current font is a system one.
        public static func items(
            current: EditorFont,
            isCurrentInstalled: Bool,
            fixedPitchFamilies: [String]
        ) -> [EditorFontMenuItem] {
            var names = Set(fixedPitchFamilies)
            var missingName: String?
            if case .family(let name) = current {
                names.insert(name)
                if !isCurrentInstalled {
                    missingName = name
                }
            }
            let sorted = names.sorted { lhs, rhs in
                switch lhs.compare(rhs, options: .caseInsensitive) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: lhs < rhs
                }
            }
            let families = sorted.map { name in
                name == missingName ? EditorFontMenuItem.missingFamily(name) : .family(name)
            }
            return [.systemMonospaced, .systemProportional] + families
        }
    }
#endif
