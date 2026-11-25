#if canImport(Darwin)
    import Foundation
    import Synchronization

    // Another app's view of one file: records where it hears the file moved, and can fail to save its changes
    final class RecordingFilePresenter: NSObject, NSFilePresenter, Sendable {
        let presentedItemOperationQueue: OperationQueue
        let moves: AsyncStream<URL>
        private let movesContinuation: AsyncStream<URL>.Continuation
        private let url: Mutex<URL>
        private let refusesToSave: Bool

        init(url: URL, refusesToSave: Bool = false) {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            presentedItemOperationQueue = queue
            (moves, movesContinuation) = AsyncStream.makeStream(of: URL.self)
            self.url = Mutex(url)
            self.refusesToSave = refusesToSave
        }

        var presentedItemURL: URL? {
            url.withLock { $0 }
        }

        func presentedItemDidMove(to newURL: URL) {
            url.withLock { $0 = newURL }
            movesContinuation.yield(newURL)
        }

        func savePresentedItemChanges(completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
            completionHandler(refusesToSave ? CocoaError(.fileWriteNoPermission) : nil)
        }
    }
#endif
