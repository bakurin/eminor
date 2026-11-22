/// Where the value of a setting comes from.
public enum SettingSource: Sendable {
    /// The file has no valid value for the setting.
    case `default`
    case file
}
