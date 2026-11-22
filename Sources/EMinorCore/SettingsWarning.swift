/// A problem with the config file that does not prevent reading it.
public enum SettingsWarning: Equatable, Sendable {
    /// The setting's value is invalid; its default applies and the value is kept in the file.
    case invalidValue(SettingKey)
    /// The `version` is not a valid version number; the file is read as the supported version.
    case invalidVersion
    /// The file has a newer format version; settings are applied where understood and the file is read-only.
    case newerVersion
}
