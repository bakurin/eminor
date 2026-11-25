import EMinorCore
import Foundation

// Acts as another process that writes `text` to a note just before each coordinated write of the CLI starts
struct ConcurrentWriterFileAccess: FileAccessCoordinating {
    var text: String

    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try body(url)
    }

    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        do {
            try Data(text.utf8).write(to: url)
        } catch {
            preconditionFailure("The test's concurrent write to \(url.path(percentEncoded: false)) failed: \(error)")
        }
        return try body(url)
    }

    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        try body(source, target)
    }
}
