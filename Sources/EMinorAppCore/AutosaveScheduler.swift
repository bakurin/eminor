#if os(macOS)
    struct AutosaveScheduler {
        struct Pending {
            let task: Task<Void, Never>
            let hasDeadlinePassed: @MainActor () -> Bool
        }

        let schedule: @MainActor (Duration, @escaping @MainActor () -> Void) -> Pending

        init(clock: any Clock<Duration>) {
            self = Self.opened(clock)
        }

        private init(schedule: @escaping @MainActor (Duration, @escaping @MainActor () -> Void) -> Pending) {
            self.schedule = schedule
        }

        // Opening the clock here keeps the deadline in the clock's own instant type
        private static func opened<C: Clock<Duration>>(_ clock: C) -> AutosaveScheduler {
            AutosaveScheduler { delay, action in
                // Computed before the task starts, so a test advancing the clock right after cannot outrun it
                let deadline = clock.now.advanced(by: delay)
                let task = Task { @MainActor in
                    do {
                        try await clock.sleep(until: deadline, tolerance: nil)
                    } catch {
                        return
                    }
                    if !Task.isCancelled {
                        action()
                    }
                }
                return Pending(task: task, hasDeadlinePassed: { clock.now >= deadline })
            }
        }
    }
#endif
