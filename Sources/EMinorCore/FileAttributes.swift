import Foundation

// What the file system tells about a note file: its timestamps and which file it is. Some platforms and file systems
// record no birth time
struct FileAttributes: Sendable, Equatable {
    let modified: Date
    let birth: Date?
    let identity: FileIdentity?

    init(modified: Date, birth: Date?, identity: FileIdentity?) {
        self.modified = modified
        self.birth = birth
        self.identity = identity
    }

    // Returns nil when nothing exists at `url`. A symbolic link is not followed
    static func read(at url: URL) throws(StoreError) -> FileAttributes? {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch  where FileOperations.isMissingFile(error) {
            return nil
        } catch {
            throw .io(url, reason: "read file attributes")
        }
        guard let modified = attributes[.modificationDate] as? Date else {
            throw .io(url, reason: "read file attributes")
        }
        return FileAttributes(
            modified: modified,
            birth: attributes[.creationDate] as? Date,
            identity: FileIdentity(attributes: attributes)
        )
    }

    // Other apps change the file without touching our frontmatter, but they do change the modification time
    func effectiveUpdated(frontmatter updated: Date?) -> Date {
        guard let updated else {
            return modified
        }
        return max(updated, modified)
    }

    // A copy keeps the original's modification time but gets a new birth time, so a birth time after the
    // modification time tells when the file was copied, not when the note was written
    func effectiveCreated(frontmatter created: Date?) -> Date {
        if let created {
            return created
        }
        if let birth, birth <= modified {
            return birth
        }
        return modified
    }
}
