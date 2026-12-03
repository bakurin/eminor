import Foundation

/// An executor that runs every job on one thread of its own, in the order the jobs were enqueued.
///
/// Work that blocks or runs long without suspending, such as coordinated file access or parsing, runs here instead of
/// on the shared cooperative pool, so it can never leave other tasks without a thread. The executor serves as an
/// actor's serial executor and as a task's preferred executor. Its thread runs at user-initiated quality of service
/// and ends once the executor has been released and every enqueued job has run. Releasing the executor never waits
/// for the thread.
public final class ThreadExecutor: SerialExecutor, TaskExecutor {
    // Every stored property is read and written only while `condition` is locked, which is what makes sharing the
    // queue between the enqueuing threads and the executor's thread safe
    private final class Queue: @unchecked Sendable {
        struct Entry {
            let job: UnownedJob
            let executor: ThreadExecutor
        }

        private let condition = NSCondition()
        private var jobs: [UnownedJob] = []
        // Keeps the executor alive while jobs wait, so a job never runs against a released executor
        private var retainedExecutor: ThreadExecutor?
        private var isClosed = false

        func append(_ job: UnownedJob, from executor: ThreadExecutor) {
            condition.lock()
            jobs.append(job)
            retainedExecutor = executor
            condition.signal()
            condition.unlock()
        }

        func close() {
            condition.lock()
            isClosed = true
            condition.signal()
            condition.unlock()
        }

        func runUntilClosed() {
            while let entry = takeJob() {
                entry.job.runSynchronously(
                    isolatedTo: entry.executor.asUnownedSerialExecutor(),
                    taskExecutor: entry.executor.asUnownedTaskExecutor()
                )
            }
        }

        // Returns nil once the queue is closed and empty. The executor is handed out with the job and released
        // outside the lock, because its last release closes this queue
        private func takeJob() -> Entry? {
            condition.lock()
            defer { condition.unlock() }
            while jobs.isEmpty && !isClosed {
                condition.wait()
            }
            guard !jobs.isEmpty else {
                return nil
            }
            let job = jobs.removeFirst()
            guard let executor = retainedExecutor else {
                preconditionFailure("A queued job always has its executor retained")
            }
            if jobs.isEmpty {
                retainedExecutor = nil
            }
            return Entry(job: job, executor: executor)
        }
    }

    private let queue = Queue()

    /// Creates an executor and starts its thread, named `name` for debugging.
    public convenience init(name: String) {
        self.init(name: name, onExit: nil)
    }

    init(name: String, onExit: (@Sendable () -> Void)?) {
        let queue = queue
        let thread = Thread {
            queue.runUntilClosed()
            onExit?()
        }
        thread.name = name
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    deinit {
        queue.close()
    }

    public func enqueue(_ job: consuming ExecutorJob) {
        queue.append(UnownedJob(job), from: self)
    }
}
