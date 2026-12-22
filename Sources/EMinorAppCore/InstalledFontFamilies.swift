#if os(macOS)
    import CoreText
    import Foundation

    /// The installed font families, as the font pop-ups in Settings list them.
    public struct InstalledFontFamilies: Equatable, Sendable {
        /// Unique family names of every installed family, in no particular order.
        public let all: [String]
        /// Unique names of the families whose every face is monospaced, in no particular order.
        ///
        /// A family counts only when all of its faces are monospaced, which keeps out proportional families that
        /// ship a single monospaced face.
        public let fixedPitch: [String]

        public init(all: [String], fixedPitch: [String]) {
            self.all = all
            self.fixedPitch = fixedPitch
        }

        /// Reads the installed families with one pass over the system's font descriptors.
        @concurrent
        public static func load() async -> InstalledFontFamilies {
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
            return InstalledFontFamilies(faces: faces)
        }

        struct Face {
            let family: String
            let isMonospaced: Bool
        }

        /// Faces with an empty family name are ignored; a family with no face that is not monospaced is fixed-pitch.
        init(faces: [Face]) {
            var isFixedPitchByFamily: [String: Bool] = [:]
            for face in faces where !face.family.isEmpty {
                isFixedPitchByFamily[face.family] = (isFixedPitchByFamily[face.family] ?? true) && face.isMonospaced
            }
            self.init(
                all: Array(isFixedPitchByFamily.keys),
                fixedPitch: isFixedPitchByFamily.filter(\.value).map(\.key)
            )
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
