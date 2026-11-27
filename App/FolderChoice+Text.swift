import EMinorAppCore

extension FolderChoice {
    var failureText: String? {
        switch self {
        case .switched:
            nil
        case .notEditable:
            ConfigFileMessages.notEditable
        case .refused:
            String(localized: "The open note could not be saved, so the notes folder was not changed.")
        case .unusable:
            String(localized: "That folder cannot be read. The previous notes folder stays open.")
        case .switchedButNotSaved:
            String(
                localized:
                    "The folder is open, but the config file could not be written. The next launch opens the previous folder."
            )
        }
    }
}
