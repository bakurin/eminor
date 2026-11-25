import EMinorCore
import Foundation
import Synchronization

// Acts as another process that changes the notes folder right after the CLI's first coordinated read, or right after
// a move the CLI makes
final class InterferingFileAccess: FileAccessCoordinating, Sendable {
    private let afterFirstRead: @Sendable () -> Void
    private let afterMove: @Sendable (URL) -> Void
    private let hasRead = Mutex(false)

    init(
        afterFirstRead: @escaping @Sendable () -> Void = {},
        afterMove: @escaping @Sendable (URL) -> Void = { _ in }
    ) {
        self.afterFirstRead = afterFirstRead
        self.afterMove = afterMove
    }

    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        let result = try body(url)
        let isFirstRead = hasRead.withLock { hasRead in
            defer { hasRead = true }
            return !hasRead
        }
        if isFirstRead {
            afterFirstRead()
        }
        return result
    }

    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try body(url)
    }

    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        let moved = try body(source, target)
        if moved {
            afterMove(target)
        }
        return moved
    }
}
