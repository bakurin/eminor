#if os(macOS)
    import AppKit

    /// Resolves editor font families installed on this Mac and builds their bold and italic faces.
    @MainActor
    public enum EditorFontFaces {
        /// The regular face of `family`, or `nil` when no installed family has exactly this name.
        ///
        /// AppKit matches family names case-insensitively; this accepts a font only when its family name equals
        /// `family`, so the editor and the Settings list agree on what "installed" means.
        public static func font(family: String, size: CGFloat) -> NSFont? {
            guard let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size),
                font.familyName == family
            else {
                return nil
            }
            return font
        }

        public static func isInstalled(_ family: String) -> Bool {
            // Any size works; only the family lookup matters
            font(family: family, size: 12) != nil
        }

        /// `base` with the bold and italic symbolic `traits` added, with the same fallback as `font(_:adding:)`.
        public static func font(_ base: NSFont, addingSymbolicTraits traits: NSFontDescriptor.SymbolicTraits) -> NSFont
        {
            var mask: NSFontTraitMask = []
            if traits.contains(.bold) {
                mask.insert(.boldFontMask)
            }
            if traits.contains(.italic) {
                mask.insert(.italicFontMask)
            }
            return font(base, adding: mask)
        }

        /// `base` with `traits` added, or the closest face its family has: bold and italic, then bold, then italic,
        /// then `base` itself.
        public static func font(_ base: NSFont, adding traits: NSFontTraitMask) -> NSFont {
            let manager = NSFontManager.shared
            var candidates: [NSFontTraitMask] = [traits]
            for single in [NSFontTraitMask.boldFontMask, .italicFontMask]
            where traits.contains(single) && traits != single {
                candidates.append(single)
            }
            for candidate in candidates {
                let converted = manager.convert(base, toHaveTrait: candidate)
                if converted.familyName == base.familyName, manager.traits(of: converted).contains(candidate) {
                    return converted
                }
            }
            return base
        }
    }
#endif
