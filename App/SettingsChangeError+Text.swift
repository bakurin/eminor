import EMinorAppCore

extension SettingsChangeError {
    var text: String {
        switch self {
        case .notEditable:
            ConfigFileMessages.notEditable
        case .invalidValue:
            String(localized: "That value is not accepted.")
        case .notSaved:
            String(localized: "The config file could not be written. Nothing was changed.")
        }
    }
}
