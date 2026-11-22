/// Why a value cannot be stored for a setting.
public enum SettingValueError: Error, Equatable, Sendable {
    /// The text is not a valid value for the setting. Frontends describe the setting's rules to the user.
    case invalidValue(SettingKey)

    /// The stable error code reported by the CLI and the control protocol.
    public var code: String {
        switch self {
        case .invalidValue:
            "invalid_argument"
        }
    }
}
