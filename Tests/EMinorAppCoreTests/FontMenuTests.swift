#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct FontMenuTests {
        @Test
        func onlySystemEntriesAreMarkedSystem() {
            #expect(TextFontMenuItem.systemProportional.isSystem)
            #expect(TextFontMenuItem.systemMonospaced.isSystem)
            #expect(!TextFontMenuItem.family("Menlo").isSystem)
            #expect(!TextFontMenuItem.missingFamily("Gone").isSystem)
            #expect(CodeFontMenuItem.systemMonospaced.isSystem)
            #expect(!CodeFontMenuItem.family("Menlo").isSystem)
            #expect(!CodeFontMenuItem.missingFamily("Gone").isSystem)
        }

        private func textItems(
            current: TextFont = .proportional,
            isInstalled: Bool = true,
            families: [String]
        ) -> [TextFontMenuItem] {
            FontMenu.textItems(current: current, isCurrentInstalled: isInstalled, families: families)
        }

        private func codeItems(
            current: CodeFont = .monospaced,
            isInstalled: Bool = true,
            families: [String]
        ) -> [CodeFontMenuItem] {
            FontMenu.codeItems(current: current, isCurrentInstalled: isInstalled, fixedPitchFamilies: families)
        }

        @Test func textMenuListsSystemEntriesFirst() {
            #expect(textItems(families: []) == [.systemProportional, .systemMonospaced])
            #expect(
                textItems(families: ["Menlo"]) == [.systemProportional, .systemMonospaced, .family("Menlo")]
            )
        }

        @Test func codeMenuListsTheSystemEntryFirst() {
            #expect(codeItems(families: []) == [.systemMonospaced])
            #expect(codeItems(families: ["Menlo"]) == [.systemMonospaced, .family("Menlo")])
        }

        @Test func textMenuSortsFamiliesIgnoringCase() {
            let listed = textItems(families: ["Menlo", "anonymous Pro", "Courier New"])
            #expect(
                listed.dropFirst(2) == [.family("anonymous Pro"), .family("Courier New"), .family("Menlo")]
            )
        }

        @Test func codeMenuSortsFamiliesIgnoringCase() {
            let listed = codeItems(families: ["Menlo", "anonymous Pro", "Courier New"])
            #expect(listed.dropFirst() == [.family("anonymous Pro"), .family("Courier New"), .family("Menlo")])
        }

        @Test func textMenuListsCurrentFamilyOnce() {
            let listed = textItems(current: .family("Menlo"), families: ["Monaco", "Menlo"])
            #expect(listed.dropFirst(2) == [.family("Menlo"), .family("Monaco")])
        }

        @Test func codeMenuListsCurrentFamilyOnce() {
            let listed = codeItems(current: .family("Menlo"), families: ["Monaco", "Menlo"])
            #expect(listed.dropFirst() == [.family("Menlo"), .family("Monaco")])
        }

        @Test func textMenuAddsMissingFamilyInSortedPosition() {
            let listed = textItems(
                current: .family("JetBrains Mono"),
                isInstalled: false,
                families: ["Menlo", "Fira Code"]
            )
            #expect(listed.dropFirst(2) == [.family("Fira Code"), .missingFamily("JetBrains Mono"), .family("Menlo")])
        }

        @Test func codeMenuAddsMissingFamilyInSortedPosition() {
            let listed = codeItems(
                current: .family("JetBrains Mono"),
                isInstalled: false,
                families: ["Menlo", "Fira Code"]
            )
            #expect(listed.dropFirst() == [.family("Fira Code"), .missingFamily("JetBrains Mono"), .family("Menlo")])
        }

        @Test func codeMenuAddsInstalledProportionalFamilyUnderItsName() {
            let listed = codeItems(current: .family("Helvetica"), families: ["Menlo"])
            #expect(listed.dropFirst() == [.family("Helvetica"), .family("Menlo")])
        }

        @Test func textMenuTreatsFamiliesDifferingInCaseAsDistinct() {
            let listed = textItems(current: .family("menlo"), isInstalled: false, families: ["Menlo"])
            #expect(listed.dropFirst(2) == [.family("Menlo"), .missingFamily("menlo")])
        }

        @Test func codeMenuTreatsFamiliesDifferingInCaseAsDistinct() {
            let listed = codeItems(current: .family("menlo"), isInstalled: false, families: ["Menlo"])
            #expect(listed.dropFirst() == [.family("Menlo"), .missingFamily("menlo")])
        }

        @Test func listsCurrentFamilyWithoutAnyFamilies() {
            #expect(textItems(current: .family("Menlo"), families: []).dropFirst(2) == [.family("Menlo")])
            #expect(codeItems(current: .family("Menlo"), families: []).dropFirst() == [.family("Menlo")])
        }

        @Test(arguments: [TextFont.monospaced, .proportional])
        func textMenuIgnoresInstallStateForSystemEntries(current: TextFont) {
            #expect(textItems(current: current, isInstalled: false, families: ["Menlo"]).count == 3)
        }

        @Test func codeMenuIgnoresInstallStateForTheSystemEntry() {
            #expect(codeItems(current: .monospaced, isInstalled: false, families: ["Menlo"]).count == 2)
        }

        @Test func listsDuplicateFamilyNamesOnce() {
            #expect(
                textItems(families: ["Menlo", "Menlo", "Monaco"]).dropFirst(2) == [.family("Menlo"), .family("Monaco")]
            )
            #expect(
                codeItems(families: ["Menlo", "Menlo", "Monaco"]).dropFirst() == [.family("Menlo"), .family("Monaco")]
            )
        }

        @Test func marksTheCurrentFamilyMissingEvenWhenListed() {
            let text = textItems(current: .family("Menlo"), isInstalled: false, families: ["Menlo", "Monaco"])
            #expect(text.dropFirst(2) == [.missingFamily("Menlo"), .family("Monaco")])
            let code = codeItems(current: .family("Menlo"), isInstalled: false, families: ["Menlo", "Monaco"])
            #expect(code.dropFirst() == [.missingFamily("Menlo"), .family("Monaco")])
        }

        @Test(arguments: [
            (TextFontMenuItem.systemMonospaced, TextFont.monospaced),
            (.systemProportional, .proportional),
            (.family("Menlo"), .family("Menlo")),
            (.missingFamily("Foo"), .family("Foo")),
        ])
        func textFontOfAnItem(item: TextFontMenuItem, expected: TextFont) {
            #expect(item.font == expected)
        }

        @Test(arguments: [
            (CodeFontMenuItem.systemMonospaced, CodeFont.monospaced),
            (.family("Menlo"), .family("Menlo")),
            (.missingFamily("Foo"), .family("Foo")),
        ])
        func codeFontOfAnItem(item: CodeFontMenuItem, expected: CodeFont) {
            #expect(item.font == expected)
        }
    }
#endif
