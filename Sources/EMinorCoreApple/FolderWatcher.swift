#if canImport(Darwin)
    import CoreServices
    import Dispatch
    import EMinorCore
    import Foundation
    import Synchronization

    /// Reports changes under a notes folder as `FolderChange` values.
    ///
    /// A watcher serves one folder and one call to `changes()`. Changes that arrive while the consumer is busy are
    /// merged into one, so nothing is dropped and nothing piles up.
    public final class FolderWatcher: Sendable {
        private struct State {
            var pending: FolderChange?
            var continuation: AsyncStream<Void>.Continuation?
            var hasStarted = false
            var liveStreamCount = 0
        }

        // Receives the FSEvents callback; holds the watcher weakly so the stream does not keep it alive
        private final class CallbackBox: Sendable {
            weak let watcher: FolderWatcher?
            let rootPath: String
            let rootExisted: Bool

            init(watcher: FolderWatcher, rootPath: String, rootExisted: Bool) {
                self.watcher = watcher
                self.rootPath = rootPath
                self.rootExisted = rootExisted
            }
        }

        // The reference is only dereferenced on the watcher's queue; other threads just pass the value along
        private struct EventStream: @unchecked Sendable {
            let reference: FSEventStreamRef
        }

        // The stream has a single consumer, so the iterator is never used concurrently
        private final class SignalReader: @unchecked Sendable {
            private var iterator: AsyncStream<Void>.Iterator

            init(_ signals: AsyncStream<Void>) {
                iterator = signals.makeAsyncIterator()
            }

            func next() async -> Void? {
                await iterator.next()
            }
        }

        // Long enough to merge the bursts of events one save produces, short enough for the switcher to feel live
        private static let latency: CFTimeInterval = 0.3

        private let root: URL
        // FSEvents delivers on a dispatch queue and is released on it
        private let queue = DispatchQueue(label: "app.eminor.folder-watcher")
        private let state = Mutex(State())

        public init(root: URL) {
            self.root = root
        }

        /// A stream of changes, or `nil` when the folder cannot be watched: it is on a volume whose changes the
        /// kernel does not see (SMB, NFS), or the event stream cannot be started. A folder that does not exist yet
        /// is watched; its creation is reported as `.everything`. The watcher is in place when this returns, so a
        /// change made right after the call is reported. Ending the stream stops watching. Only the first call
        /// returns a stream.
        public func changes() -> AsyncStream<FolderChange>? {
            let isFirstCall = state.withLock { state in
                defer { state.hasStarted = true }
                return !state.hasStarted
            }
            guard isFirstCall, Self.isOnLocalVolume(root), let rootPath = Self.realPath(of: root) else {
                return nil
            }

            let rootExisted = FileManager.default.fileExists(atPath: rootPath)
            let (signals, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            state.withLock { $0.continuation = continuation }
            guard let eventStream = makeEventStream(rootPath: rootPath, rootExisted: rootExisted).map(EventStream.init)
            else {
                state.withLock { $0.continuation = nil }
                return nil
            }
            continuation.onTermination = { [self] _ in
                stop(eventStream)
            }

            let reader = SignalReader(signals)
            return AsyncStream<FolderChange>(unfolding: { [self] in
                while await reader.next() != nil {
                    if let change = takePending() {
                        return change
                    }
                }
                return nil
            })
        }

        // MARK: Test hooks

        var liveStreamCount: Int {
            state.withLock { $0.liveStreamCount }
        }

        var pendingChange: FolderChange? {
            state.withLock { $0.pending }
        }

        // Returns once every stop queued so far has run
        func waitForStop() {
            queue.sync {}
        }

        // The nearest existing ancestor decides: a folder that does not exist yet lives on its parent's volume
        private static func isOnLocalVolume(_ url: URL) -> Bool {
            var candidate = url
            while !FileManager.default.fileExists(atPath: candidate.path), candidate.path != "/" {
                candidate = candidate.deletingLastPathComponent()
            }
            let values = try? candidate.resourceValues(forKeys: [.volumeIsLocalKey])
            return values?.volumeIsLocal ?? true
        }

        // FSEvents reports real paths, so symbolic links (`/var` for `/private/var`) and the on-disk case are
        // resolved up front; for a missing folder the nearest existing ancestor is resolved
        private static func realPath(of url: URL) -> String? {
            var existing = url.standardizedFileURL
            var missing: [String] = []
            while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
                missing.insert(existing.lastPathComponent, at: 0)
                existing = existing.deletingLastPathComponent()
            }
            guard let resolved = realpath(existing.path, nil) else {
                return nil
            }
            defer { free(resolved) }
            return missing.reduce(String(cString: resolved)) { ($0 as NSString).appendingPathComponent($1) }
        }

        private func makeEventStream(rootPath: String, rootExisted: Bool) -> FSEventStreamRef? {
            let box = CallbackBox(watcher: self, rootPath: rootPath, rootExisted: rootExisted)
            var context = FSEventStreamContext(
                version: 0,
                info: Unmanaged.passUnretained(box).toOpaque(),
                retain: { info in
                    guard let info else { return nil }
                    _ = Unmanaged<CallbackBox>.fromOpaque(info).retain()
                    return info
                },
                release: { info in
                    guard let info else { return }
                    Unmanaged<CallbackBox>.fromOpaque(info).release()
                },
                copyDescription: nil
            )
            let flags = FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
                    | kFSEventStreamCreateFlagWatchRoot
            )
            guard
                let eventStream = FSEventStreamCreate(
                    nil,
                    { _, info, count, eventPaths, eventFlags, _ in
                        guard let info else { return }
                        let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
                        let paths = unsafeBitCast(eventPaths, to: CFArray.self) as? [String] ?? []
                        let flags = Array(UnsafeBufferPointer(start: eventFlags, count: count))
                        box.watcher?.receive(
                            FolderWatcher.events(
                                paths: paths,
                                flags: flags,
                                rootPath: box.rootPath,
                                rootExisted: box.rootExisted
                            )
                        )
                    },
                    &context,
                    [rootPath] as CFArray,
                    FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                    Self.latency,
                    flags
                )
            else {
                return nil
            }
            FSEventStreamSetDispatchQueue(eventStream, queue)
            state.withLock { $0.liveStreamCount += 1 }
            guard FSEventStreamStart(eventStream) else {
                stop(EventStream(reference: eventStream))
                return nil
            }
            // Start returns before fseventsd has registered the stream; the flush round-trips to it, so a change
            // made after changes() returns is not lost
            FSEventStreamFlushSync(eventStream)
            return eventStream
        }

        private func stop(_ eventStream: EventStream) {
            let continuation = state.withLock { state in
                defer { state.continuation = nil }
                return state.continuation
            }
            queue.async { [self] in
                FSEventStreamStop(eventStream.reference)
                FSEventStreamInvalidate(eventStream.reference)
                FSEventStreamRelease(eventStream.reference)
                state.withLock { $0.liveStreamCount -= 1 }
            }
            // Finishing a finished stream does nothing, and runs no termination handler twice
            continuation?.finish()
        }

        private func receive(_ events: [FolderEvent]) {
            let change = FolderChange(events: events)
            if case .notes(let paths, let metadataOnly) = change, paths.isEmpty, metadataOnly.isEmpty {
                return
            }
            let continuation = state.withLock { state -> AsyncStream<Void>.Continuation? in
                guard state.continuation != nil else {
                    return nil
                }
                state.pending = state.pending.map { $0.merging(change) } ?? change
                return state.continuation
            }
            continuation?.yield()
        }

        private func takePending() -> FolderChange? {
            state.withLock { state in
                defer { state.pending = nil }
                return state.pending
            }
        }
    }
#endif
