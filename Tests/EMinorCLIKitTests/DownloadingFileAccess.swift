import EMinorCore
import EMinorTestSupport
import Foundation

// Stands in for a sync provider: the first coordinated read of a file reports it as downloaded, as the real read of a
// cloud-only file does once the content has arrived
final class DownloadingFileAccess: FileAccessCoordinating, Sendable {
    private let availability: FakeContentAvailability
    private let inner = PassThroughFileAccess()

    init(availability: FakeContentAvailability) {
        self.availability = availability
    }

    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        availability.setLocal(true, at: url)
        return try inner.coordinateReading(at: url, body)
    }

    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T {
        try inner.coordinateWriting(at: url, body)
    }

    func coordinateMoving(
        from source: URL,
        to target: URL,
        _ body: (URL, URL) throws(StoreError) -> Bool
    ) throws(StoreError) -> Bool {
        try inner.coordinateMoving(from: source, to: target, body)
    }
}
