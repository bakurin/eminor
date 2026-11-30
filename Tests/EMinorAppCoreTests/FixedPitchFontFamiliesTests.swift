#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct FixedPitchFontFamiliesTests {
        @Test func listsFixedPitchFamiliesOnly() async {
            let families = await FixedPitchFontFamilies.load()
            #expect(families.contains("Menlo"))
            #expect(families.contains("Monaco"))
            #expect(!families.contains("Helvetica"))
        }

        @Test func hasNoDuplicates() async {
            let families = await FixedPitchFontFamilies.load()
            #expect(Set(families).count == families.count)
        }

        @Test(
            arguments: [
                ([("Menlo", true), ("Menlo", true)], ["Menlo"]),
                ([("Mixed", true), ("Mixed", false)], []),
                ([("Mixed", false), ("Mixed", true)], []),
                ([("Helvetica", false)], []),
                ([("Menlo", true), ("Helvetica", false), ("Monaco", true)], ["Menlo", "Monaco"]),
                ([("", true)], []),
                ([], []),
            ] as [([(String, Bool)], [String])]
        )
        func aggregatesOnlyFamiliesWhoseEveryFaceIsMonospaced(faces: [(String, Bool)], expected: [String]) {
            let families = FixedPitchFontFamilies.fixedPitchFamilies(
                among: faces.map { FixedPitchFontFamilies.Face(family: $0.0, isMonospaced: $0.1) }
            )
            #expect(families.sorted() == expected)
        }
    }
#endif
