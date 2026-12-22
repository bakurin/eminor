#if os(macOS)
    import EMinorCore
    import Foundation

    /// Decides what the Text font and Code font pop-ups list.
    public enum FontMenu {
        /// System Proportional and System Monospaced, then all families sorted by name ignoring case.
        ///
        /// The configured family is always listed so the pop-up has a selection: it is added when it is not in
        /// `families`, and marked `.missingFamily` when `isCurrentInstalled` is `false`. `isCurrentInstalled` is
        /// ignored when the current font is a system one.
        public static func textItems(
            current: TextFont,
            isCurrentInstalled: Bool,
            families: [String]
        ) -> [TextFontMenuItem] {
            [.systemProportional, .systemMonospaced]
                + familyItems(
                    families,
                    current: current.familyName,
                    isCurrentInstalled: isCurrentInstalled,
                    family: TextFontMenuItem.family,
                    missingFamily: TextFontMenuItem.missingFamily
                )
        }

        /// System Monospaced, then the fixed-pitch families sorted by name ignoring case.
        ///
        /// The configured family is always listed so the pop-up has a selection: it is added when it is not
        /// fixed-pitch, and marked `.missingFamily` when `isCurrentInstalled` is `false`. `isCurrentInstalled` is
        /// ignored when the current font is the system one.
        public static func codeItems(
            current: CodeFont,
            isCurrentInstalled: Bool,
            fixedPitchFamilies: [String]
        ) -> [CodeFontMenuItem] {
            [.systemMonospaced]
                + familyItems(
                    fixedPitchFamilies,
                    current: current.familyName,
                    isCurrentInstalled: isCurrentInstalled,
                    family: CodeFontMenuItem.family,
                    missingFamily: CodeFontMenuItem.missingFamily
                )
        }

        private static func familyItems<Item>(
            _ families: [String],
            current: String?,
            isCurrentInstalled: Bool,
            family: (String) -> Item,
            missingFamily: (String) -> Item
        ) -> [Item] {
            var names = Set(families)
            if let current {
                names.insert(current)
            }
            let sorted = names.sorted { lhs, rhs in
                switch lhs.compare(rhs, options: .caseInsensitive) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: lhs < rhs
                }
            }
            return sorted.map { name in
                name == current && !isCurrentInstalled ? missingFamily(name) : family(name)
            }
        }
    }

#endif
