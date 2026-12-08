import EMinorAppCore

extension NoteExportError {
    var text: String {
        switch self {
        case .insideNotesFolder:
            String(localized: "Choose a folder outside the notes folder.")
        case .noPermission:
            String(localized: "E Minor is not allowed to write there. Choose another folder.")
        case .noSpace:
            String(localized: "There is not enough space on that disk. Free some space or choose another disk.")
        case .failed:
            String(localized: "The file could not be saved. Try again or choose another folder.")
        }
    }
}
