#if canImport(Darwin)
    import Dispatch
    import Foundation
    import Synchronization

    /// Reports changes to the configuration file, however an editor or the CLI writes it.
    ///
    /// The watch set follows the file through directories that do not exist yet, directories and files that are
    /// symbolic links, and atomic replacement, so a change is seen whichever way the file is saved.
    public final class ConfigWatcher: Sendable {
        struct WatchedPath: Equatable {
            let path: String
            let events: DispatchSource.FileSystemEvent
        }

        private struct State {
            var generation = 0
            var sources: [any DispatchSourceFileSystemObject] = []
            var continuation: AsyncStream<Void>.Continuation?
            var eventCount = 0
            var openDescriptorCount = 0
        }

        private static var directoryEvents: DispatchSource.FileSystemEvent { [.write, .delete, .rename] }
        private static var fileEvents: DispatchSource.FileSystemEvent {
            [.write, .extend, .attrib, .delete, .rename, .link]
        }

        private static let maximumRebuildAttempts = 3

        private let fileURL: URL
        private let homeDirectory: URL
        // Dispatch sources are the only API that delivers file system events for a descriptor
        private let queue = DispatchQueue(label: "app.eminor.config-watcher")
        private let state = Mutex(State())

        public init(fileURL: URL, homeDirectory: URL) {
            self.fileURL = fileURL
            self.homeDirectory = homeDirectory
        }

        /// A stream that yields once per batch of changes. The watch set is in place when this returns, so a change
        /// made right after the call is reported. Only the newest value is buffered; ending the stream stops watching.
        /// A second call ends the stream of the first.
        public func changes() -> AsyncStream<Void> {
            let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let (generation, previous) = state.withLock { state in
                state.generation += 1
                let previous = state.continuation
                state.continuation = continuation
                Self.cancel(&state)
                return (state.generation, previous)
            }
            // Finishing runs the termination handler, which takes the state lock
            previous?.finish()
            continuation.onTermination = { [weak self] _ in
                self?.stop(generation: generation)
            }
            rebuild(generation: generation)
            return stream
        }

        // The counters and the wait below exist for tests
        var eventCount: Int {
            state.withLock { $0.eventCount }
        }

        var openDescriptorCount: Int {
            state.withLock { $0.openDescriptorCount }
        }

        // Returns once every cancel handler queued so far has run
        func waitForCancellation() {
            queue.sync {}
        }

        static func watchSet(fileURL: URL, homeDirectory: URL) -> [WatchedPath] {
            var result: [WatchedPath] = []
            func add(_ path: String, _ events: DispatchSource.FileSystemEvent) {
                if let index = result.firstIndex(where: { $0.path == path }) {
                    result[index] = WatchedPath(path: path, events: result[index].events.union(events))
                } else {
                    result.append(WatchedPath(path: path, events: events))
                }
            }

            let configDirectory = fileURL.deletingLastPathComponent()
            let candidates = [configDirectory, configDirectory.deletingLastPathComponent(), homeDirectory]
            if let nearest = candidates.first(where: { isWatchableDirectory($0.path) }) {
                add(nearest.path, directoryEvents)
            }
            if isSymbolicLink(configDirectory.path),
                isWatchableDirectory(configDirectory.deletingLastPathComponent().path)
            {
                add(configDirectory.deletingLastPathComponent().path, directoryEvents)
            }

            if FileManager.default.fileExists(atPath: fileURL.path) {
                add(fileURL.path, fileEvents)
            }
            if isSymbolicLink(fileURL.path), let target = linkTarget(of: fileURL) {
                let targetDirectory = target.deletingLastPathComponent()
                if isWatchableDirectory(targetDirectory.path) {
                    add(targetDirectory.path, directoryEvents)
                }
            }
            return result
        }

        private static func isWatchableDirectory(_ path: String) -> Bool {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
                && access(path, R_OK) == 0
        }

        private static func isSymbolicLink(_ path: String) -> Bool {
            var info = stat()
            return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
        }

        // The resolved file when it exists, otherwise where the dangling link points
        private static func linkTarget(of link: URL) -> URL? {
            if FileManager.default.fileExists(atPath: link.path) {
                return link.resolvingSymlinksInPath()
            }
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else {
                return nil
            }
            return URL(filePath: destination, relativeTo: link.deletingLastPathComponent()).standardizedFileURL
        }

        // Callers hold the state lock
        private static func cancel(_ state: inout State) {
            for source in state.sources {
                source.cancel()
            }
            state.sources = []
        }

        private func stop(generation: Int) {
            state.withLock { state in
                guard state.generation == generation else {
                    return
                }
                Self.cancel(&state)
                state.continuation = nil
            }
        }

        private func rebuild(generation: Int) {
            state.withLock { state in
                guard state.generation == generation, state.continuation != nil else {
                    return
                }
                // A path created between listing the set and opening it would never report its creation, so the
                // set is listed again after the sources are in place
                for _ in 0..<Self.maximumRebuildAttempts {
                    Self.cancel(&state)
                    let watchSet = Self.watchSet(fileURL: fileURL, homeDirectory: homeDirectory)
                    install(watchSet, generation: generation, in: &state)
                    if Self.watchSet(fileURL: fileURL, homeDirectory: homeDirectory) == watchSet { return }
                }
            }
        }

        private func install(_ watchSet: [WatchedPath], generation: Int, in state: inout State) {
            for watched in watchSet {
                let descriptor = open(watched.path, O_EVTONLY)
                // A path that cannot be opened is skipped; its parent directory reports its later creation
                guard descriptor >= 0 else { continue }
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: descriptor,
                    eventMask: watched.events,
                    queue: queue
                )
                source.setEventHandler { [weak self] in
                    self?.handleEvent(generation: generation)
                }
                source.setCancelHandler { [weak self] in
                    close(descriptor)
                    self?.state.withLock { $0.openDescriptorCount -= 1 }
                }
                state.openDescriptorCount += 1
                state.sources.append(source)
                source.resume()
            }
        }

        private func handleEvent(generation: Int) {
            rebuild(generation: generation)
            let continuation = state.withLock { state -> AsyncStream<Void>.Continuation? in
                guard state.generation == generation else {
                    return nil
                }
                state.eventCount += 1
                return state.continuation
            }
            continuation?.yield()
        }
    }
#endif
