import Foundation

/// The versions already copied this session, so a resolution that did not stick never costs a second copy.
///
/// Identity is the bytes: a date and size could match two different versions, and the second would then be dropped.
/// The memory is bounded; when it fills it forgets everything, which can only cost a duplicate copy, never a lost one.
struct KeptConflictVersions {
    static let maximumByteCount = 8 * 1024 * 1024

    private struct Key: Hashable {
        let path: NotePath
        let contents: Data
    }

    private var keys: Set<Key> = []
    private var byteCount = 0

    func contains(_ contents: Data, at path: NotePath) -> Bool {
        keys.contains(Key(path: path, contents: contents))
    }

    mutating func insert(_ contents: Data, at path: NotePath) {
        if byteCount + contents.count > Self.maximumByteCount {
            keys.removeAll()
            byteCount = 0
        }
        if keys.insert(Key(path: path, contents: contents)).inserted {
            byteCount += contents.count
        }
    }
}
