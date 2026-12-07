import EMinorCore
import Foundation
import Synchronization

// Blocks the next coordinated read or write inside its block until released, so a test can act while a store call
// is in flight. A held call blocks the store's own thread, never one of the shared pool's
public final class GatedFileAccess: FileAccessCoordinating {
    public enum Gate: Sendable {
        case reading
        case writing
    }

    private struct State {
        var holdsNext: Gate?
        var readCount = 0
    }

    private let state = Mutex(State())
    private let gate = DispatchSemaphore(value: 0)
    private let entries: AsyncStream<Void>
    private let entry: AsyncStream<Void>.Continuation

    public init() {
        (entries, entry) = AsyncStream.makeStream()
    }

    public func holdNext(_ access: Gate) {
        state.withLock { $0.holdsNext = access }
    }

    public func waitUntilHeld() async {
        var iterator = entries.makeAsyncIterator()
        _ = await iterator.next()
    }

    public func release() {
        gate.signal()
    }

    public var readCount: Int {
        state.withLock { $0.readCount }
    }

    public func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        state.withLock { $0.readCount += 1 }
        holdIfGated(.reading)
        return try body(url)
    }

    public func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        holdIfGated(.writing)
        return try body(url)
    }

    public func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        try body(source, target)
    }

    private func holdIfGated(_ access: Gate) {
        let isHeld = state.withLock { state in
            guard state.holdsNext == access else {
                return false
            }
            state.holdsNext = nil
            return true
        }
        guard isHeld else {
            return
        }
        entry.yield()
        gate.wait()
    }
}
