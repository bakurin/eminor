import Foundation

/// Why a folder store operation failed.
///
/// Messages and reasons never contain note content or titles.
public enum StoreError: Error, Equatable, Sendable {
    /// The path is not a valid root-relative note path.
    case invalidPath(String)
    /// No note exists at the path.
    case notFound(NotePath)
    /// A note with a clashing name already exists at the target path.
    case nameTaken(NotePath)
    /// The file changed on disk since it was last read; nothing was written.
    case conflict(NotePath)
    /// The file is not valid UTF-8; it can be listed but is never read as a note or written.
    case invalidEncoding(NotePath)
    /// A file system operation failed; `reason` names the operation.
    case io(URL, reason: String)
    /// No note matches the ref, given as typed.
    case unknownRef(String)
    /// Several notes match the ref, given as typed; `candidates` are sorted by path.
    case ambiguousRef(String, candidates: [NotePath])
    /// The note's frontmatter cannot be parsed, so the operation cannot edit its metadata.
    case frontmatterInvalid(NotePath)
    /// The file is larger than the size limit the caller asked for.
    case tooLarge(NotePath)
    /// The note's content is not on this device and the caller did not wait for it.
    case notDownloaded(NotePath)

    /// The stable error code from the CLI and control protocol specs.
    public var code: String {
        switch self {
        case .invalidPath, .tooLarge:
            "invalid_argument"
        case .notFound, .unknownRef:
            "not_found"
        case .ambiguousRef:
            "ambiguous"
        case .frontmatterInvalid:
            "frontmatter_invalid"
        case .nameTaken:
            "name_taken"
        case .conflict:
            "conflict"
        case .invalidEncoding, .io, .notDownloaded:
            "io_error"
        }
    }
}
