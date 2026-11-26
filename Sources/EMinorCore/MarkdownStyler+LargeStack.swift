import Foundation

extension MarkdownStyler {
    /// Runs recursive parsing work on a thread whose stack is far larger than a cooperative pool thread's.
    enum LargeStack {
        static let size = 256 << 20

        private final class Job {
            let work: () -> Void

            init(work: @escaping () -> Void) {
                self.work = work
            }
        }

        /// Returns nil when the thread cannot be created; the work then never runs
        // The caller joins the thread before returning, so the work never outlives the call
        static func run<Result: Sendable>(_ work: @escaping @Sendable () -> Result) -> Result? {
            // Written by the new thread only, and read after the join that orders the two
            let box = ResultBox<Result>()
            let job = Job { box.value = work() }

            var attributes = pthread_attr_t()
            guard pthread_attr_init(&attributes) == 0 else {
                return nil
            }
            defer { pthread_attr_destroy(&attributes) }
            guard pthread_attr_setstacksize(&attributes, size) == 0 else {
                return nil
            }

            let context = Unmanaged.passRetained(job).toOpaque()
            #if canImport(Darwin)
                var thread: pthread_t?
                let status = pthread_create(
                    &thread,
                    &attributes,
                    { context in
                        Unmanaged<Job>.fromOpaque(context).takeRetainedValue().work()
                        return nil
                    },
                    context
                )
                guard status == 0, let thread else {
                    Unmanaged<Job>.fromOpaque(context).release()
                    return nil
                }
            #else
                var thread = pthread_t()
                let status = pthread_create(
                    &thread,
                    &attributes,
                    { context in
                        if let context {
                            Unmanaged<Job>.fromOpaque(context).takeRetainedValue().work()
                        }
                        return nil
                    },
                    context
                )
                guard status == 0 else {
                    Unmanaged<Job>.fromOpaque(context).release()
                    return nil
                }
            #endif
            pthread_join(thread, nil)
            return box.value
        }

        // Safe to share: the single writer finishes before the reader's join returns
        private final class ResultBox<Value>: @unchecked Sendable {
            var value: Value?
        }
    }
}
