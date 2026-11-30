import EMinorAppCore
import Foundation

extension NoteInfoStatus {
    var text: String {
        switch self {
        case .conflictNote: String(localized: "Conflict note")
        case .frontmatterInvalid: String(localized: "Invalid frontmatter")
        case .unsavedChanges: String(localized: "Unsaved changes")
        case .saveFailed: String(localized: "The note could not be saved. It will be tried again on the next edit.")
        case .conflictSaved(let path): String(localized: "Conflict saved as \(path.filename)")
        }
    }
}
