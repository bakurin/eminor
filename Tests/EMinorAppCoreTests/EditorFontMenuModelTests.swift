#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct EditorFontMenuModelTests {
        @Test func startsEmptyBeforeTheFirstLoad() {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            #expect(model.fixedPitchFamilies.isEmpty)
        }

        @Test func publishesTheLoadedFamilies() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let load = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: ["Menlo"])
            await load.value
            #expect(model.fixedPitchFamilies == ["Menlo"])
        }

        @Test func keepsTheLatestResultWhenLoadsFinishOutOfOrder() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let first = model.refresh()
            // Each load reaches the loader off the main actor, so call indices follow refreshes only when awaited
            await loader.waitUntilCalled(times: 1)
            let second = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 1, with: ["Monaco"])
            loader.resume(call: 0, with: ["Menlo"])
            await first.value
            await second.value
            #expect(model.fixedPitchFamilies == ["Monaco"])
        }

        @Test func aCancelledLoadNeverPublishes() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let first = model.refresh()
            await loader.waitUntilCalled(times: 1)
            first.cancel()
            loader.resume(call: 0, with: ["Menlo"])
            await first.value
            #expect(model.fixedPitchFamilies.isEmpty)
        }

        @Test func aLaterRefreshReplacesTheListIncludingAShrinkingOne() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let first = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: ["Menlo", "Monaco"])
            await first.value
            #expect(model.fixedPitchFamilies == ["Menlo", "Monaco"])

            let second = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 1, with: ["Monaco"])
            await second.value
            #expect(model.fixedPitchFamilies == ["Monaco"])
        }

        @Test func anEmptyResultClearsEarlierFamilies() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let first = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: ["Menlo"])
            await first.value

            let second = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 1, with: [])
            await second.value
            #expect(model.fixedPitchFamilies.isEmpty)
        }

        @Test func itemsMarkAnUninstalledCurrentFamilyMissing() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { $0 == "Menlo" })
            #expect(model.items(current: .family("Menlo")).dropFirst(2) == [.family("Menlo")])
            #expect(model.items(current: .family("Gone")).dropFirst(2) == [.missingFamily("Gone")])
        }

        @Test(arguments: [EditorFont.monospaced, .proportional])
        func itemsDoNotAskAboutSystemFonts(current: EditorFont) {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in false })
            #expect(model.items(current: current) == [.systemMonospaced, .systemProportional])
        }

        @Test func itemsIncludeTheLoadedFamilies() async {
            let loader = ControlledFontFamilyLoader()
            let model = EditorFontMenuModel(loadFamilies: loader.load, isInstalled: { _ in true })
            let load = model.refresh()
            await loader.waitUntilCalled(times: 1)
            loader.resume(call: 0, with: ["Menlo"])
            await load.value
            #expect(model.items(current: .monospaced).dropFirst(2) == [.family("Menlo")])
        }
    }
#endif
