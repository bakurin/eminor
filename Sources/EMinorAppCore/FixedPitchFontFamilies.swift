#if os(macOS)
    import CoreText
    import Foundation

    /// Lists the installed font families whose every face is fixed-pitch.
    public enum FixedPitchFontFamilies {
        /// Unique family names in no particular order.
        ///
        /// A family counts only when all of its faces are monospaced, which keeps out proportional families that
        /// ship a single monospaced face.
        @concurrent
        public static func load() async -> [String] {
            let collection = CTFontCollectionCreateFromAvailableFonts(nil)
            let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor] ?? []
            var faces: [Face] = []
            for descriptor in descriptors {
                guard let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String
                else {
                    continue
                }
                faces.append(Face(family: family, isMonospaced: isMonospacedFace(descriptor)))
            }
            return fixedPitchFamilies(among: faces)
        }

        struct Face {
            let family: String
            let isMonospaced: Bool
        }

        /// Families that have at least one face and no face that is not monospaced; faces with an empty family
        /// name are ignored.
        static func fixedPitchFamilies(among faces: [Face]) -> [String] {
            var isFixedPitchByFamily: [String: Bool] = [:]
            for face in faces where !face.family.isEmpty {
                isFixedPitchByFamily[face.family] = (isFixedPitchByFamily[face.family] ?? true) && face.isMonospaced
            }
            return isFixedPitchByFamily.filter(\.value).map(\.key)
        }

        private static func isMonospacedFace(_ descriptor: CTFontDescriptor) -> Bool {
            guard
                let traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute) as? [CFString: Any],
                let symbolic = traits[kCTFontSymbolicTrait] as? NSNumber
            else {
                return false
            }
            return CTFontSymbolicTraits(rawValue: symbolic.uint32Value).contains(.traitMonoSpace)
        }
    }
#endif
