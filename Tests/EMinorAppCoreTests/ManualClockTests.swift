#if os(macOS)
    import EMinorTestSupport
    import Synchronization
    import Testing

    struct ManualClockTests {
        @Test
        func sleeperResumesOnlyWhenAdvancedPastItsDeadline() async throws {
            let clock = ManualClock()
            let woke = Mutex(false)
            // Taken before the task starts, which may be after the clock has already advanced
            let deadline = clock.now.advanced(by: .milliseconds(500))
            let task = Task {
                try await clock.sleep(until: deadline)
                woke.withLock { $0 = true }
            }
            await Task.yield()
            clock.advance(by: .milliseconds(499))
            await Task.yield()
            #expect(!woke.withLock { $0 })
            clock.advance(by: .milliseconds(1))
            try await task.value
            #expect(woke.withLock { $0 })
        }

        @Test
        func passedDeadlineReturnsAtOnce() async throws {
            let clock = ManualClock()
            clock.advance(by: .seconds(10))
            try await clock.sleep(until: clock.now.advanced(by: .seconds(-1)))
            try await clock.sleep(until: clock.now)
        }

        @Test
        func sleepersResumeInDeadlineOrder() async throws {
            let clock = ManualClock()
            let order = Mutex<[Int]>([])
            // Taken before the task starts, which may be after the clock has already advanced
            let lateDeadline = clock.now.advanced(by: .seconds(2))
            let earlyDeadline = clock.now.advanced(by: .seconds(1))
            let late = Task {
                try await clock.sleep(until: lateDeadline)
                order.withLock { $0.append(2) }
            }
            let early = Task {
                try await clock.sleep(until: earlyDeadline)
                order.withLock { $0.append(1) }
            }
            await Task.yield()
            await Task.yield()
            clock.advance(by: .seconds(1))
            try await early.value
            #expect(order.withLock { $0 } == [1])
            clock.advance(by: .seconds(1))
            try await late.value
            #expect(order.withLock { $0 } == [1, 2])
        }

        @Test
        func cancellationEndsASleep() async {
            let clock = ManualClock()
            let task = Task {
                try await clock.sleep(until: clock.now.advanced(by: .seconds(60)))
            }
            await Task.yield()
            task.cancel()
            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }

        @Test
        func sleepingInACancelledTaskThrows() async {
            let clock = ManualClock()
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await clock.sleep(until: clock.now.advanced(by: .seconds(60)))
            }
            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }
    }
#endif
