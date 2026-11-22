import Foundation

// The file a path names, as the file system tells files apart: a rename keeps it, a copy or a file written anew and
// renamed over the old one does not
struct FileIdentity: Sendable, Equatable {
    let volumeNumber: UInt64
    let fileNumber: UInt64

    // Returns nil when the attributes carry no volume or file number
    init?(attributes: [FileAttributeKey: Any]) {
        guard let volumeNumber = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
            let fileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        else {
            return nil
        }
        self.volumeNumber = volumeNumber
        self.fileNumber = fileNumber
    }
}
