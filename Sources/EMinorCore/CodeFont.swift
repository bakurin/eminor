/// The font of code blocks and inline code.
///
/// Code is always monospaced, so there is no proportional case: `init(rawValue:)` rejects `""` and
/// `"proportional"` (exact, case-sensitive match), and any other name that is not `"monospaced"` is a family.
/// `.family` is not checked against the installed fonts. Its name is never empty and never a reserved word;
/// code that builds `.family` directly must keep this, or the value does not round-trip.
public enum CodeFont: Hashable, Sendable, RawRepresentable {
    case monospaced
    case family(String)

    public init?(rawValue: String) {
        switch rawValue {
        case "", "proportional":
            return nil
        case "monospaced":
            self = .monospaced
        default:
            self = .family(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .monospaced: "monospaced"
        case .family(let name): name
        }
    }

    /// The family name, or `nil` for a system font.
    public var familyName: String? {
        if case .family(let name) = self { name } else { nil }
    }
}
