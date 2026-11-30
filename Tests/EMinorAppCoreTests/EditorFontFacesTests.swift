#if os(macOS)
    import AppKit
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorFontFacesTests {
        @Test func installedFamilyResolvesAtTheRequestedSize() throws {
            let font = try #require(EditorFontFaces.font(family: "Menlo", size: 15))
            #expect(font.familyName == "Menlo")
            #expect(font.pointSize == 15)
            #expect(EditorFontFaces.isInstalled("Menlo"))
        }

        @Test(arguments: ["menlo", "MENLO", "No Such Font"])
        func nameThatIsNotAnExactInstalledFamilyDoesNotResolve(name: String) {
            #expect(EditorFontFaces.font(family: name, size: 13) == nil)
            #expect(!EditorFontFaces.isInstalled(name))
        }

        @Test func boldAndItalicGiveTheBoldItalicFace() throws {
            let base = try #require(EditorFontFaces.font(family: "Menlo", size: 13))
            let font = EditorFontFaces.font(base, adding: [.boldFontMask, .italicFontMask])
            let traits = NSFontManager.shared.traits(of: font)
            #expect(font.familyName == "Menlo")
            #expect(traits.contains(.boldFontMask))
            #expect(traits.contains(.italicFontMask))
        }

        @Test func boldGivesTheBoldFace() throws {
            let base = try #require(EditorFontFaces.font(family: "Menlo", size: 13))
            let font = EditorFontFaces.font(base, adding: .boldFontMask)
            let traits = NSFontManager.shared.traits(of: font)
            #expect(font.familyName == "Menlo")
            #expect(traits.contains(.boldFontMask))
            #expect(!traits.contains(.italicFontMask))
        }

        @Test func italicGivesTheItalicFace() throws {
            let base = try #require(EditorFontFaces.font(family: "Menlo", size: 13))
            let font = EditorFontFaces.font(base, adding: .italicFontMask)
            let traits = NSFontManager.shared.traits(of: font)
            #expect(font.familyName == "Menlo")
            #expect(traits.contains(.italicFontMask))
            #expect(!traits.contains(.boldFontMask))
        }

        @Test func noTraitsKeepTheRegularFace() throws {
            let base = try #require(EditorFontFaces.font(family: "Menlo", size: 13))
            let font = EditorFontFaces.font(base, adding: [])
            #expect(font.fontName == base.fontName)
            #expect(font.pointSize == base.pointSize)
        }

        @Test func symbolicTraitsMapToTheSameFacesAsMasks() throws {
            let base = try #require(EditorFontFaces.font(family: "Menlo", size: 13))
            let both = EditorFontFaces.font(base, addingSymbolicTraits: [.bold, .italic])
            let expected = EditorFontFaces.font(base, adding: [.boldFontMask, .italicFontMask])
            #expect(both.fontName == expected.fontName)
            #expect(EditorFontFaces.font(base, addingSymbolicTraits: []).fontName == base.fontName)
        }

        private enum Face: Sendable {
            case regular, bold, italic
        }

        private struct FallbackCase: Sendable {
            let family: String
            let traits: NSFontTraitMask
            let expected: Face
        }

        // Fixtures are stock macOS families: Monaco has neither bold nor italic, Comic Sans MS has bold only,
        // Bodoni 72 Oldstyle has italic only
        nonisolated private static let fallbackCases: [FallbackCase] = [
            FallbackCase(family: "Monaco", traits: .boldFontMask, expected: .regular),
            FallbackCase(family: "Monaco", traits: .italicFontMask, expected: .regular),
            FallbackCase(family: "Monaco", traits: [.boldFontMask, .italicFontMask], expected: .regular),
            FallbackCase(family: "Comic Sans MS", traits: .italicFontMask, expected: .regular),
            FallbackCase(family: "Comic Sans MS", traits: [.boldFontMask, .italicFontMask], expected: .bold),
            FallbackCase(family: "Bodoni 72 Oldstyle", traits: .boldFontMask, expected: .regular),
            FallbackCase(family: "Bodoni 72 Oldstyle", traits: [.boldFontMask, .italicFontMask], expected: .italic),
        ]

        @Test(arguments: fallbackCases)
        private func familyWithoutTheFaceFallsBackToTheClosestOne(testCase: FallbackCase) throws {
            let base = try #require(EditorFontFaces.font(family: testCase.family, size: 13))
            let font = EditorFontFaces.font(base, adding: testCase.traits)
            let resultTraits = NSFontManager.shared.traits(of: font)
            #expect(font.familyName == testCase.family)
            switch testCase.expected {
            case .bold:
                #expect(resultTraits.contains(.boldFontMask))
                #expect(!resultTraits.contains(.italicFontMask))
            case .italic:
                #expect(resultTraits.contains(.italicFontMask))
                #expect(!resultTraits.contains(.boldFontMask))
            case .regular:
                #expect(font.fontName == base.fontName)
            }
        }
    }
#endif
