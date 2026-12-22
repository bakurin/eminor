#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct InstalledFontFamiliesTests {
        @Test func fixedPitchListsFixedPitchFamiliesOnly() async {
            let families = await InstalledFontFamilies.load()
            #expect(families.fixedPitch.contains("Menlo"))
            #expect(families.fixedPitch.contains("Monaco"))
            #expect(!families.fixedPitch.contains("Helvetica"))
        }

        @Test func allListsProportionalAndFixedPitchFamilies() async {
            let families = await InstalledFontFamilies.load()
            #expect(families.all.contains("Helvetica"))
            #expect(families.all.contains("Menlo"))
        }

        @Test func hasNoDuplicates() async {
            let families = await InstalledFontFamilies.load()
            #expect(Set(families.all).count == families.all.count)
            #expect(Set(families.fixedPitch).count == families.fixedPitch.count)
        }

        @Test(
            arguments: [
                ([("Menlo", true), ("Menlo", true)], ["Menlo"], ["Menlo"]),
                ([("Mixed", true), ("Mixed", false)], ["Mixed"], []),
                ([("Mixed", false), ("Mixed", true)], ["Mixed"], []),
                ([("Helvetica", false)], ["Helvetica"], []),
                (
                    [("Menlo", true), ("Helvetica", false), ("Monaco", true)],
                    ["Helvetica", "Menlo", "Monaco"], ["Menlo", "Monaco"]
                ),
                ([("", true), ("", false)], [], []),
                ([], [], []),
            ] as [([(String, Bool)], [String], [String])]
        )
        func derivesBothListsFromFaces(faces: [(String, Bool)], all: [String], fixedPitch: [String]) {
            let families = InstalledFontFamilies(
                faces: faces.map { InstalledFontFamilies.Face(family: $0.0, isMonospaced: $0.1) }
            )
            #expect(families.all.sorted() == all)
            #expect(families.fixedPitch.sorted() == fixedPitch)
        }
    }
#endif
