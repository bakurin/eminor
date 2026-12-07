import Foundation

/// Tells whether a file's content is on the device and asks the file provider to bring it there.
///
/// A provider such as iCloud Drive can remove a file's content and keep only its metadata; reading such a file
/// downloads it and blocks until it arrives. The store consults this before every read it does not want to wait for.
public protocol FileContentAvailability: Sendable {
    /// Whether the content of the file at `url` can be read without waiting for a download. Reads no content and never
    /// waits. `true` for a missing file: the read that follows reports it.
    func isContentLocal(at url: URL) -> Bool

    /// Asks the provider to download the file at `url` and returns whether it accepted the request. Returns promptly,
    /// before the download completes.
    func requestDownload(at url: URL) -> Bool
}
