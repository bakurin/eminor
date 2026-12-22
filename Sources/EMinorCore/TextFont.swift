/// The font of all editor text except code.
///
/// `.family` is not checked against the installed fonts. Its name is never empty and never a reserved word
/// (`monospaced`, `proportional`); values built through `init(rawValue:)` keep this, and code that builds
/// `.family` directly must too, or the value does not round-trip.
public enum TextFont: Hashable, Sendable, RawRepresentable {
    case monospaced
    case proportional
    case family(String)

    public init?(rawValue: String) {
        switch rawValue {
        case "":
            return nil
        case "monospaced":
            self = .monospaced
        case "proportional":
            self = .proportional
        default:
            self = .family(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .monospaced: "monospaced"
        case .proportional: "proportional"
        case .family(let name): name
        }
    }

    /// The family name, or `nil` for a system font.
    public var familyName: String? {
        if case .family(let name) = self { name } else { nil }
    }
}
