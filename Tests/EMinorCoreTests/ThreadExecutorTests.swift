import Foundation
import Synchronization
import Testing

@testable import EMinorCore

struct ThreadExecutorTests {
    private actor Probe {
        nonisolated let executor: ThreadExecutor

        nonisolated var unownedExecutor: UnownedSerialExecutor {
            executor.asUnownedSerialExecutor()
        }

        init(executor: ThreadExecutor) {
            self.executor = executor
        }

        func threadName() -> String? {
            ThreadExecutorTests.currentThreadName()
        }
    }

    // `Thread.current` is unavailable in async code, so threads are named from synchronous helpers
    private static func currentThreadName() -> String? {
        Thread.current.name
    }

    @concurrent
    private static func concurrentThreadName() async -> String? {
        currentThreadName()
    }

    @Test func tasksPreferringTheExecutorRunInTheOrderTheyWereCreated() async {
        let executor = ThreadExecutor(name: "test.order")
        let order = Mutex<[Int]>([])

        var tasks: [Task<Void, Never>] = []
        for number in 0..<200 {
            tasks.append(Task(executorPreference: executor) { order.withLock { $0.append(number) } })
        }
        for task in tasks {
            await task.value
        }

        #expect(order.withLock { $0 } == Array(0..<200))
    }

    @Test func anActorOnTheExecutorRunsOnItsThread() async {
        let probe = Probe(executor: ThreadExecutor(name: "test.actor"))

        #expect(await probe.threadName() == "test.actor")
        #expect(await Self.concurrentThreadName() != "test.actor")
    }

    @Test func concurrentWorkPreferringTheExecutorRunsOnItsThread() async {
        let executor = ThreadExecutor(name: "test.preference")

        let name = await withTaskExecutorPreference(executor) {
            await Self.concurrentThreadName()
        }

        #expect(name == "test.preference")
    }

    @Test func anActorCallingItselfFromAPreferredTaskKeepsOneThread() async {
        let executor = ThreadExecutor(name: "test.shared")
        let probe = Probe(executor: executor)

        let names = await Task(executorPreference: executor) {
            [await probe.threadName(), await Self.concurrentThreadName(), await probe.threadName()]
        }.value

        #expect(names == ["test.shared", "test.shared", "test.shared"])
    }

    @Test(.timeLimit(.minutes(1))) func releasingTheExecutorEndsItsThread() async {
        let (exits, exit) = AsyncStream<Void>.makeStream()
        var executor: ThreadExecutor? = ThreadExecutor(name: "test.exit", onExit: { exit.yield() })
        if let executor {
            await Task(executorPreference: executor) {}.value
        }

        executor = nil

        var iterator = exits.makeAsyncIterator()
        await iterator.next()
        #expect(executor == nil)
    }
}
