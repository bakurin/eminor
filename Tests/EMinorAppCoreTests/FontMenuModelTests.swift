#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct FontMenuModelTests {
        private func makeModel(
            _ loader: ControlledFontFamilyLoader,
            isInstalled: @escaping (String) -> Bool = { _ in true }
        ) -> FontMenuModel {
            FontMenuModel(loadFamilies: loader.load, isInstalled: isInstalled)
        }

        private func families(all: [String], fixedPitch: [String]) -> InstalledFontFamilies {
            InstalledFontFamilies(all: all, fixedPitch: fixedPitch)
        }

        @Test func startsEmptyBeforeTheFirstLoad() {
            let model = makeModel(ControlledFontFamilyLoader())
            #expect(model.families.all.isEmpty)
            #expect(model.families.fixedPitch.isEmpty)
        }

        @Test func oneRefreshPublishesBothLists() async {
            let loader = ControlledFontFamilyLoader()
            let model = makeModel(loader)
            let load = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: families(all: ["Helvetica", "Menlo"], fixedPitch: ["Menlo"]))
            await load.value
            #expect(model.families.all == ["Helvetica", "Menlo"])
            #expect(model.families.fixedPitch == ["Menlo"])
        }

        @Test func keepsTheLatestResultWhenLoadsFinishOutOfOrder() async {
            let loader = ControlledFontFamilyLoader()
            let model = makeModel(loader)
            let first = model.refresh()
            // Each load reaches the loader off the main actor, so call indices follow refreshes only when awaited
            await loader.waitUntilCalled(times: 1)
            let second = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 1, with: families(all: ["Monaco"], fixedPitch: ["Monaco"]))
            loader.resume(call: 0, with: families(all: ["Menlo"], fixedPitch: ["Menlo"]))
            await first.value
            await second.value
            #expect(model.families.all == ["Monaco"])
            #expect(model.families.fixedPitch == ["Monaco"])
        }

        @Test func aCancelledLoadNeverPublishes() async {
            let loader = ControlledFontFamilyLoader()
            let model = makeModel(loader)
            let first = model.refresh()
            await loader.waitUntilCalled(times: 1)
            first.cancel()
            loader.resume(call: 0, with: families(all: ["Menlo"], fixedPitch: ["Menlo"]))
            await first.value
            #expect(model.families.all.isEmpty)
            #expect(model.families.fixedPitch.isEmpty)
        }

        @Test func anEmptyResultClearsEarlierFamilies() async {
            let loader = ControlledFontFamilyLoader()
            let model = makeModel(loader)
            let first = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: families(all: ["Menlo"], fixedPitch: ["Menlo"]))
            await first.value

            let second = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 1, with: families(all: [], fixedPitch: []))
            await second.value
            #expect(model.families.all.isEmpty)
            #expect(model.families.fixedPitch.isEmpty)
        }

        @Test func itemsMarkAnUninstalledCurrentFamilyMissingInBothMenus() {
            let model = makeModel(ControlledFontFamilyLoader(), isInstalled: { $0 == "Menlo" })
            #expect(model.textItems(current: .family("Menlo")).dropFirst(2) == [.family("Menlo")])
            #expect(model.textItems(current: .family("Gone")).dropFirst(2) == [.missingFamily("Gone")])
            #expect(model.codeItems(current: .family("Menlo")).dropFirst() == [.family("Menlo")])
            #expect(model.codeItems(current: .family("Gone")).dropFirst() == [.missingFamily("Gone")])
        }

        @Test(arguments: [TextFont.monospaced, .proportional])
        func textItemsDoNotAskAboutSystemFonts(current: TextFont) {
            let model = makeModel(ControlledFontFamilyLoader(), isInstalled: { _ in false })
            #expect(model.textItems(current: current) == [.systemProportional, .systemMonospaced])
        }

        @Test func codeItemsDoNotAskAboutTheSystemFont() {
            let model = makeModel(ControlledFontFamilyLoader(), isInstalled: { _ in false })
            #expect(model.codeItems(current: .monospaced) == [.systemMonospaced])
        }

        @Test func itemsUseTheMatchingLoadedList() async {
            let loader = ControlledFontFamilyLoader()
            let model = makeModel(loader)
            let load = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: families(all: ["Helvetica", "Menlo"], fixedPitch: ["Menlo"]))
            await load.value
            #expect(model.textItems(current: .proportional).dropFirst(2) == [.family("Helvetica"), .family("Menlo")])
            #expect(model.codeItems(current: .monospaced).dropFirst() == [.family("Menlo")])
        }
    }
#endif
