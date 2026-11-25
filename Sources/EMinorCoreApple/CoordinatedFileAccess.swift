#if canImport(Darwin)
    import EMinorCore
    import Foundation

    /// File access coordinated with other processes and sync engines through `NSFileCoordinator`.
    ///
    /// Reads never ask other apps to save their unsaved changes; writes do, so the store compares against what other
    /// writers hold. A move is announced to presenters only when the body reports that it moved the file. A
    /// coordination failure is reported as `StoreError.io`.
    public struct CoordinatedFileAccess: FileAccessCoordinating {
        public init() {}

        public func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            var result: Result<T, StoreError>?
            var coordinationError: NSError?
            // Scanning reads every note, so a plain coordinated read would make every open editor save on each command
            NSFileCoordinator(filePresenter: nil).coordinate(
                readingItemAt: url,
                options: .withoutChanges,
                error: &coordinationError
            ) { coordinatedURL in
                result = Result { () throws(StoreError) -> T in try body(coordinatedURL) }
            }
            return try Self.outcome(of: result, accessing: url)
        }

        public func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
            var result: Result<T, StoreError>?
            var coordinationError: NSError?
            // Other writers flush their unsaved text first, so the store's comparison reports a conflict instead of
            // writing over text that would later come back as a conflict note
            NSFileCoordinator(filePresenter: nil).coordinate(
                writingItemAt: url,
                options: .forMerging,
                error: &coordinationError
            ) { coordinatedURL in
                result = Result { () throws(StoreError) -> T in try body(coordinatedURL) }
            }
            return try Self.outcome(of: result, accessing: url)
        }

        public func coordinateMoving(
            from source: URL,
            to target: URL,
            _ body: (URL, URL) throws(StoreError) -> Bool
        ) throws(StoreError) -> Bool {
            var result: Result<Bool, StoreError>?
            var coordinationError: NSError?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            // The store never replaces an existing target, and a case-only rename targets the note itself, which
            // `.forReplacing` would announce to its presenters as deleted
            coordinator.coordinate(
                writingItemAt: source,
                options: .forMoving,
                writingItemAt: target,
                options: [],
                error: &coordinationError
            ) { coordinatedSource, coordinatedTarget in
                coordinator.item(at: coordinatedSource, willMoveTo: coordinatedTarget)
                let moveResult = Result { () throws(StoreError) -> Bool in
                    try body(coordinatedSource, coordinatedTarget)
                }
                if case .success(true) = moveResult {
                    coordinator.item(at: coordinatedSource, didMoveTo: coordinatedTarget)
                }
                result = moveResult
            }
            return try Self.outcome(of: result, accessing: source)
        }

        // The accessor runs only when coordination succeeded, so a missing result means coordination failed, whether or
        // not it reported an error
        private static func outcome<T>(of result: Result<T, StoreError>?, accessing url: URL) throws(StoreError) -> T {
            guard let result else {
                throw .io(url, reason: "coordinate file access")
            }
            return try result.get()
        }
    }
#endif
