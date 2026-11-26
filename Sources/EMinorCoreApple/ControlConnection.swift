#if canImport(Darwin)
    import Dispatch
    import EMinorCore
    import Foundation
    import Synchronization

    // One accepted client. The connection owns its descriptor and closes it once, after the last dispatch source
    // watching it has run its cancel handler
    final class ControlConnection: Sendable {
        private enum Phase {
            case reading
            case handling
            case writing
            case closed
        }

        private struct Sources {
            var read: (any DispatchSourceRead)?
            var timer: (any DispatchSourceTimer)?
            var write: (any DispatchSourceWrite)?
        }

        private struct State {
            var phase = Phase.reading
            var watchers = 0
            var request = Data()
            var reply = Data()
            var readSource: (any DispatchSourceRead)?
            var idleTimer: (any DispatchSourceTimer)?
            var writeSource: (any DispatchSourceWrite)?

            mutating func takeSources() -> Sources {
                defer {
                    readSource = nil
                    idleTimer = nil
                    writeSource = nil
                }
                return Sources(read: readSource, timer: idleTimer, write: writeSource)
            }
        }

        private enum Start {
            case alreadyClosed
            case rejected
            case watching(read: any DispatchSourceRead, timer: any DispatchSourceTimer)
        }

        private let socket: UnixSocket
        private let queue: DispatchQueue
        private let handler: any ControlHandling
        private let idleTimeout: Duration
        private let allowedUID: uid_t
        private let onClosed: @Sendable (ControlConnection) -> Void
        private let state = Mutex(State())

        private static let readChunkSize = 65_536

        private var idleInterval: DispatchTimeInterval {
            let (seconds, attoseconds) = idleTimeout.components
            let nanoseconds = seconds * 1_000_000_000 + attoseconds / 1_000_000_000
            return .nanoseconds(Int(clamping: max(nanoseconds, 0)))
        }

        init(
            socket: UnixSocket,
            queue: DispatchQueue,
            handler: any ControlHandling,
            idleTimeout: Duration,
            allowedUID: uid_t,
            onClosed: @escaping @Sendable (ControlConnection) -> Void
        ) {
            self.socket = socket
            self.queue = queue
            self.handler = handler
            self.idleTimeout = idleTimeout
            self.allowedUID = allowedUID
            self.onClosed = onClosed
        }

        func begin() {
            // The phase check and the peer lookup share one critical section, so a `close()` that won the race has
            // already released the descriptor and nothing here touches it
            let start: Start = state.withLock { state in
                guard state.phase == .reading else {
                    return .alreadyClosed
                }
                // A peer whose identity cannot be read is treated like one with the wrong UID
                guard let uid = try? socket.peerUID(), uid == allowedUID else {
                    return .rejected
                }
                let readSource = DispatchSource.makeReadSource(fileDescriptor: socket.descriptor, queue: queue)
                let idleTimer = DispatchSource.makeTimerSource(queue: queue)
                readSource.setEventHandler { [self] in readAvailable() }
                readSource.setCancelHandler { [self] in sourceDidCancel() }
                idleTimer.setEventHandler { [self] in close() }
                idleTimer.schedule(deadline: .now() + idleInterval)
                state.watchers = 1
                state.readSource = readSource
                state.idleTimer = idleTimer
                return .watching(read: readSource, timer: idleTimer)
            }
            switch start {
            case .alreadyClosed:
                return
            case .rejected:
                close()
            case .watching(let read, let timer):
                read.activate()
                timer.activate()
            }
        }

        func close() {
            let (sources, closeNow) = state.withLock { state -> (Sources, Bool) in
                guard state.phase != .closed else {
                    return (Sources(), false)
                }
                state.phase = .closed
                return (state.takeSources(), state.watchers == 0)
            }
            sources.timer?.cancel()
            sources.read?.cancel()
            sources.write?.cancel()
            if closeNow {
                releaseDescriptor()
            }
        }

        private func sourceDidCancel() {
            let closeNow = state.withLock { state in
                state.watchers -= 1
                return state.phase == .closed && state.watchers == 0
            }
            if closeNow {
                releaseDescriptor()
            }
        }

        private func releaseDescriptor() {
            socket.close()
            onClosed(self)
        }

        private func readAvailable() {
            var chunk = [UInt8](repeating: 0, count: Self.readChunkSize)
            while true {
                let count: Int?
                do {
                    count = try chunk.withUnsafeMutableBytes { try socket.read(into: $0) }
                } catch {
                    close()
                    return
                }
                guard let count else {
                    return
                }
                if count == 0 {
                    finishReading(isTooLarge: false)
                    return
                }
                if append(chunk.prefix(count)) {
                    return
                }
            }
        }

        // Returns true once the request is complete or over the limit, so the caller stops reading
        private func append(_ bytes: ArraySlice<UInt8>) -> Bool {
            let outcome: (isFinished: Bool, isTooLarge: Bool, timer: (any DispatchSourceTimer)?) = state.withLock {
                state in
                guard state.phase == .reading else {
                    return (true, false, nil)
                }
                state.request.append(contentsOf: bytes)
                if let end = state.request.firstIndex(of: UInt8(ascii: "\n")) {
                    let size = end - state.request.startIndex
                    state.request = state.request.prefix(size)
                    return (true, size > ControlProtocol.maximumRequestSize, nil)
                }
                if state.request.count > ControlProtocol.maximumRequestSize {
                    return (true, true, nil)
                }
                return (false, false, state.idleTimer)
            }
            outcome.timer?.schedule(deadline: .now() + idleInterval)
            if outcome.isFinished {
                finishReading(isTooLarge: outcome.isTooLarge)
            }
            return outcome.isFinished
        }

        private func finishReading(isTooLarge: Bool) {
            let (request, read, timer) = state.withLock { state in
                guard state.phase == .reading else {
                    return (nil as Data?, nil as (any DispatchSourceRead)?, nil as (any DispatchSourceTimer)?)
                }
                state.phase = .handling
                defer {
                    state.readSource = nil
                    state.idleTimer = nil
                    state.request = Data()
                }
                return (state.request, state.readSource, state.idleTimer)
            }
            guard let request else {
                return
            }
            timer?.cancel()
            read?.cancel()
            if isTooLarge {
                reply(
                    with: .failure(
                        ControlError(
                            code: .badRequest,
                            message: "the request is larger than \(ControlProtocol.maximumRequestSize) bytes"
                        )
                    )
                )
                return
            }
            Task { [self] in
                reply(with: await response(to: request))
            }
        }

        private func response(to request: Data) async -> ControlResponse {
            do {
                let command = try ControlCommand.parse(request)
                return .success(try await handler.handle(command).json)
            } catch {
                return .failure(error)
            }
        }

        private func reply(with response: ControlResponse) {
            let source: (any DispatchSourceWrite)? = state.withLock { state in
                guard state.phase == .handling else {
                    return nil
                }
                let source = DispatchSource.makeWriteSource(fileDescriptor: socket.descriptor, queue: queue)
                source.setEventHandler { [self] in writeAvailable() }
                source.setCancelHandler { [self] in sourceDidCancel() }
                state.phase = .writing
                state.reply = response.line
                state.writeSource = source
                state.watchers += 1
                return source
            }
            source?.activate()
        }

        private func writeAvailable() {
            let isFinished = state.withLock { state in
                guard state.phase == .writing else {
                    return false
                }
                while !state.reply.isEmpty {
                    do {
                        let written = try state.reply.withUnsafeBytes { try socket.write($0) }
                        guard let written else {
                            return false
                        }
                        state.reply.removeFirst(written)
                    } catch {
                        // A client that is gone cannot receive the reply
                        return true
                    }
                }
                return true
            }
            if isFinished {
                close()
            }
        }
    }
#endif
