import EMinorCore
import Synchronization
import Testing

// Records every command and answers from a script. While held, commands wait until `release()`, so a test controls
// when a slow handler finishes
public final class RecordingControlHandler: ControlHandling {
    private struct Arrival {
        let id: Int
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var commands: [ControlCommand] = []
        var isHeld = false
        var heldCommands: [CheckedContinuation<Void, Never>] = []
        var arrivals: [Arrival] = []
        var nextArrivalID = 0
    }

    private let respond: @Sendable (ControlCommand) -> Result<ControlResult, ControlError>
    private let state = Mutex(State())

    public init(
        respond: @escaping @Sendable (ControlCommand) -> Result<ControlResult, ControlError> = { _ in
            .success(.ping(app: "test"))
        }
    ) {
        self.respond = respond
    }

    public var commands: [ControlCommand] {
        state.withLock { $0.commands }
    }

    public func hold() {
        state.withLock { $0.isHeld = true }
    }

    public func release() {
        let waiting = state.withLock { state in
            state.isHeld = false
            defer { state.heldCommands = [] }
            return state.heldCommands
        }
        for continuation in waiting {
            continuation.resume()
        }
    }

    // Returns once at least `count` commands have reached the handler. A command that never arrives is recorded as a
    // test failure after `timeout`, so a lost request fails the test instead of hanging the run
    public func waitForCommands(
        count: Int,
        timeout: Duration = .seconds(10),
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let id = state.withLock { state in
            defer { state.nextArrivalID += 1 }
            return state.nextArrivalID
        }
        let timer = Task {
            try await Task.sleep(for: timeout)
            let expired = state.withLock { state in
                let index = state.arrivals.firstIndex { $0.id == id }
                return index.map { state.arrivals.remove(at: $0) }
            }
            if let expired {
                Issue.record(
                    "\(count) command(s) did not reach the handler within \(timeout)",
                    sourceLocation: sourceLocation
                )
                expired.continuation.resume()
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isReached = state.withLock { state in
                if state.commands.count >= count {
                    return true
                }
                state.arrivals.append(Arrival(id: id, count: count, continuation: continuation))
                return false
            }
            if isReached {
                continuation.resume()
            }
        }
        timer.cancel()
    }

    public func handle(_ command: ControlCommand) async throws(ControlError) -> ControlResult {
        let ready = state.withLock { state in
            state.commands.append(command)
            let ready = state.arrivals.filter { $0.count <= state.commands.count }
            state.arrivals.removeAll { $0.count <= state.commands.count }
            return ready
        }
        for arrival in ready {
            arrival.continuation.resume()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let proceeds = state.withLock { state in
                if state.isHeld {
                    state.heldCommands.append(continuation)
                    return false
                }
                return true
            }
            if proceeds {
                continuation.resume()
            }
        }
        return try respond(command).get()
    }
}
