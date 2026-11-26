#if os(macOS)
    import EMinorCore

    // How a notes folder remembers its last open note: by `id`, or by path for a note that has none yet
    enum LastNoteReference: Equatable {
        case id(NoteID)
        case path(NotePath)

        private static let idPrefix = "id:"
        private static let pathPrefix = "path:"

        init?(storedValue: String) {
            if storedValue.hasPrefix(Self.idPrefix),
                let id = NoteID(String(storedValue.dropFirst(Self.idPrefix.count)))
            {
                self = .id(id)
            } else if storedValue.hasPrefix(Self.pathPrefix),
                // A stored value that is not a valid path means no remembered note
                let path = try? NotePath(String(storedValue.dropFirst(Self.pathPrefix.count)))
            {
                self = .path(path)
            } else {
                return nil
            }
        }

        var storedValue: String {
            switch self {
            case .id(let id):
                Self.idPrefix + id.description
            case .path(let path):
                Self.pathPrefix + path.description
            }
        }
    }
#endif
