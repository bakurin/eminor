/// Why a string is not a valid tag.
public enum TagError: Error, Equatable, Sendable {
    /// The tag is empty, or contains only the leading `#`.
    case empty
    /// The tag contains a character that is not a letter, a number, `_`, `/` or `-`.
    case invalidCharacter(Character)
}

/// A note tag.
///
/// Every character is a letter, a number, `_`, `/` or `-`; `/` expresses hierarchy (`work/clients`). Two tags are
/// equal when their names are equal after Unicode lowercasing, which is not full case folding: `Straße` and
/// `STRASSE` are different tags.
public struct Tag: Hashable, Sendable {
    /// The tag as written, without a leading `#`.
    public let name: String
    private let identity: String

    /// Validates `raw`, removing one leading `#`.
    ///
    /// - Throws: `TagError.empty` when nothing is left after the `#`, `TagError.invalidCharacter` for the first
    ///   character that is not allowed.
    public init(_ raw: String) throws(TagError) {
        let name = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard !name.isEmpty else {
            throw .empty
        }
        if let invalid = name.first(where: { !Self.isAllowed($0) }) {
            throw .invalidCharacter(invalid)
        }
        self.name = name
        self.identity = name.lowercased()
    }

    public static func == (lhs: Tag, rhs: Tag) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    /// Whether `other` is this tag or nested under it: `work` includes `Work`, `work/clients` and
    /// `work/clients/acme`, but not `workshop` or `work-life`. A nested tag does not include its parent.
    ///
    /// Names compare as for equality: case-insensitively, canonically equivalent spellings match, accents count.
    public func includes(_ other: Tag) -> Bool {
        // A tag never has a combining mark right after `/`, so a prefix ending in `/` cannot split a character
        other == self || other.identity.hasPrefix(identity + "/")
    }

    private static func isAllowed(_ character: Character) -> Bool {
        switch character {
        case "_", "/", "-":
            true
        default:
            CharacterClass.isLetterOrNumber(character)
        }
    }
}
