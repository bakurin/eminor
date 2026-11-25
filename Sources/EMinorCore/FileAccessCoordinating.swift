import Foundation

/// Wraps every read, write and move of a note file, so platforms with file coordination can serialise access with
/// other processes and sync engines.
///
/// Each method runs `body` exactly once, with the URL to use for the access, and returns its result. Implementations
/// report their own failures as `StoreError.io`.
public protocol FileAccessCoordinating: Sendable {
    /// Runs `body` while reading the file at `url` is coordinated.
    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T

    /// Runs `body` while writing the file at `url` is coordinated. `body` may also read the file.
    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T

    /// Runs `body` while moving the file at `source` to `target` is coordinated.
    ///
    /// `body` returns whether it moved the file, so a coordinator announces only moves that happened; the method
    /// returns that value.
    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool
}

/// File access without coordination, for platforms that have none.
public struct PassThroughFileAccess: FileAccessCoordinating {
    public init() {}

    public func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try body(url)
    }

    public func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try body(url)
    }

    public func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        try body(source, target)
    }
}
