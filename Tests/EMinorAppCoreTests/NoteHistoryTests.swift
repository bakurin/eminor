#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct NoteHistoryTests {
        private func entry(_ name: String, mode: NoteOpenMode = .markdown) throws -> NoteHistory.Entry {
            NoteHistory.Entry(
                key: .path(try NotePath("\(name).md")),
                mode: mode,
                position: NotePosition(topOffset: 3, selection: 1..<2)
            )
        }

        @Test
        func visitPushesOntoBackAndClearsForward() throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: .forward)
            history.record(try entry("b"), onto: .back, clearingForward: true)
            #expect(history.availability == HistoryAvailability(canGoBack: true, canGoForward: false))
            #expect(history.take(.back) == (try entry("b")))
        }

        @Test
        func historyMovesDoNotClearTheOtherStack() throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: .back)
            history.record(try entry("b"), onto: .forward)
            history.record(try entry("c"), onto: .back)
            #expect(history.availability == HistoryAvailability(canGoBack: true, canGoForward: true))
            #expect(history.take(.forward) == (try entry("b")))
        }

        @Test
        func takeAndPutRoundTrip() throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: .back)
            history.record(try entry("b"), onto: .forward)
            let taken = (history.take(.back), history.take(.forward))
            let back = try #require(taken.0)
            let forward = try #require(taken.1)
            #expect(history.availability == HistoryAvailability(canGoBack: false, canGoForward: false))
            history.record(back, onto: .back)
            history.record(forward, onto: .forward)
            #expect(history.take(.back) == (try entry("a")))
            #expect(history.take(.forward) == (try entry("b")))
        }

        @Test
        func emptyStacksReturnNil() {
            var history = NoteHistory()
            #expect(history.take(.back) == nil)
            #expect(history.take(.forward) == nil)
        }

        @Test(arguments: [NoteHistory.Direction.back, .forward])
        func entryForTheNoteOnTopIsNotPushedTwice(direction: NoteHistory.Direction) throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: direction)
            history.record(try entry("a", mode: .visual), onto: direction)
            history.record(try entry("b"), onto: direction)
            history.record(try entry("a"), onto: direction)
            var taken: [NoteHistory.Entry] = []
            while let next = direction == .back ? history.take(.back) : history.take(.forward) {
                taken.append(next)
            }
            #expect(taken.count == 3)
        }

        @Test(arguments: [NoteHistory.Direction.back, .forward])
        func entryForTheNoteOnTopReplacesIt(direction: NoteHistory.Direction) throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: direction)
            history.record(try entry("a", mode: .visual), onto: direction)

            #expect(history.take(direction) == (try entry("a", mode: .visual)))
            #expect(history.take(direction) == nil)
        }

        @Test(arguments: [NoteHistory.Direction.back, .forward])
        func oldestEntryIsDroppedBeyondTheCap(direction: NoteHistory.Direction) throws {
            var history = NoteHistory()
            for index in 0...NoteHistory.capacity {
                history.record(try entry("n\(index)"), onto: direction)
            }
            var taken: [NoteHistory.Entry] = []
            while let next = direction == .back ? history.take(.back) : history.take(.forward) {
                taken.append(next)
            }
            #expect(taken.count == NoteHistory.capacity)
            #expect(taken.first == (try entry("n\(NoteHistory.capacity)")))
            #expect(taken.last == (try entry("n1")))
        }

        @Test
        func removeDropsEveryEntryOfAKeyFromBothStacks() throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: .back)
            history.record(try entry("b"), onto: .back)
            history.record(try entry("a"), onto: .back)
            history.record(try entry("a"), onto: .forward)
            history.record(try entry("c"), onto: .forward)
            history.remove(.path(try NotePath("a.md")))
            #expect(history.take(.back) == (try entry("b")))
            #expect(history.take(.back) == nil)
            #expect(history.take(.forward) == (try entry("c")))
            #expect(history.take(.forward) == nil)
        }

        @Test
        func clearEmptiesBothStacks() throws {
            var history = NoteHistory()
            history.record(try entry("a"), onto: .back)
            history.record(try entry("b"), onto: .forward)
            history.clear()
            #expect(history.availability == HistoryAvailability(canGoBack: false, canGoForward: false))
        }
    }
#endif
