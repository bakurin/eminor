import Foundation

/// An availability for platforms and tools without removed content: every file is local and no download is
/// accepted.
public struct LocalFileContent: FileContentAvailability {
    public init() {}

    public func isContentLocal(at url: URL) -> Bool {
        true
    }

    public func requestDownload(at url: URL) -> Bool {
        false
    }
}
