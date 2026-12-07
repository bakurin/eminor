#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import Foundation

    // A file whose content the provider removed keeps its metadata and is flagged dataless; `lstat` does not
    // materialise it, unlike reading it
    public struct DatalessContentAvailability: FileContentAvailability {
        public init() {}

        public func isContentLocal(at url: URL) -> Bool {
            var status = stat()
            guard lstat(url.path, &status) == 0 else {
                return true
            }
            return !Self.isDataless(flags: status.st_flags)
        }

        static func isDataless(flags: UInt32) -> Bool {
            flags & UInt32(SF_DATALESS) != 0
        }

        public func requestDownload(at url: URL) -> Bool {
            do {
                try FileManager.default.startDownloadingUbiquitousItem(at: url)
                return true
            } catch {
                return false
            }
        }
    }
#endif
