import EMinorAppCore
import Foundation

extension NoteMetadataEditError {
    var text: String {
        switch self {
        case .notFound:
            String(localized: "The note no longer exists.")
        case .conflict:
            String(localized: "The note was changed elsewhere. Its tags were not changed; try again.")
        case .unreadable:
            String(localized: "The note cannot be read, so its tags cannot be changed.")
        case .frontmatterInvalid:
            String(localized: "The note's frontmatter is invalid, so its tags were not changed.")
        case .notDownloaded:
            String(localized: "The note is still downloading. Try again once it has arrived.")
        case .couldNotSave:
            String(localized: "The tags could not be saved. Check that the notes folder is writable and try again.")
        }
    }
}
