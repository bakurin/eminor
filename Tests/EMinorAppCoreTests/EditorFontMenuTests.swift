#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct EditorFontMenuTests {
        private func items(
            current: EditorFont = .monospaced,
            isInstalled: Bool = true,
            families: [String]
        ) -> [EditorFontMenuItem] {
            EditorFontMenu.items(current: current, isCurrentInstalled: isInstalled, fixedPitchFamilies: families)
        }

        @Test func listsSystemEntriesFirst() {
            #expect(items(families: []) == [.systemMonospaced, .systemProportional])
            #expect(
                items(families: ["Menlo"]) == [.systemMonospaced, .systemProportional, .family("Menlo")]
            )
        }

        @Test func sortsFamiliesIgnoringCase() {
            let listed = items(families: ["Menlo", "anonymous Pro", "Courier New"])
            #expect(
                listed.dropFirst(2) == [.family("anonymous Pro"), .family("Courier New"), .family("Menlo")]
            )
        }

        @Test func listsCurrentFixedPitchFamilyOnce() {
            let listed = items(current: .family("Menlo"), families: ["Monaco", "Menlo"])
            #expect(listed.dropFirst(2) == [.family("Menlo"), .family("Monaco")])
        }

        @Test func addsMissingFamilyInSortedPosition() {
            let listed = items(
                current: .family("JetBrains Mono"),
                isInstalled: false,
                families: ["Menlo", "Fira Code"]
            )
            #expect(listed.dropFirst(2) == [.family("Fira Code"), .missingFamily("JetBrains Mono"), .family("Menlo")])
        }

        @Test func addsInstalledProportionalFamilyUnderItsName() {
            let listed = items(current: .family("Helvetica"), families: ["Menlo"])
            #expect(listed.dropFirst(2) == [.family("Helvetica"), .family("Menlo")])
        }

        @Test func treatsFamiliesDifferingInCaseAsDistinct() {
            let listed = items(current: .family("menlo"), isInstalled: false, families: ["Menlo"])
            #expect(listed.dropFirst(2) == [.family("Menlo"), .missingFamily("menlo")])
        }

        @Test func listsCurrentFamilyWithoutAnyFamilies() {
            #expect(items(current: .family("Menlo"), families: []).dropFirst(2) == [.family("Menlo")])
        }

        @Test(arguments: [EditorFont.monospaced, .proportional])
        func ignoresInstallStateForSystemEntries(current: EditorFont) {
            #expect(items(current: current, isInstalled: false, families: ["Menlo"]).count == 3)
        }

        @Test func listsDuplicateFamilyNamesOnce() {
            let listed = items(families: ["Menlo", "Menlo", "Monaco"])
            #expect(listed.dropFirst(2) == [.family("Menlo"), .family("Monaco")])
        }

        @Test func marksTheCurrentFamilyMissingEvenWhenListedAsFixedPitch() {
            let listed = items(current: .family("Menlo"), isInstalled: false, families: ["Menlo", "Monaco"])
            #expect(listed.dropFirst(2) == [.missingFamily("Menlo"), .family("Monaco")])
        }

        @Test(arguments: [
            (EditorFontMenuItem.systemMonospaced, EditorFont.monospaced),
            (.systemProportional, .proportional),
            (.family("Menlo"), .family("Menlo")),
            (.missingFamily("Foo"), .family("Foo")),
        ])
        func fontOfAnItem(item: EditorFontMenuItem, expected: EditorFont) {
            #expect(item.font == expected)
        }
    }
#endif
