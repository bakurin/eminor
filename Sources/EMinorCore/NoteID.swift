import Foundation

/// The identity of a note: the UUID stored in its frontmatter `id`.
///
/// Any UUID version is accepted when reading; new IDs are UUIDv7. The textual form is always the
/// lowercase canonical `8-4-4-4-12` representation.
public struct NoteID: Hashable, Sendable, CustomStringConvertible {
    let uuid: UUID

    init(uuid: UUID) {
        self.uuid = uuid
    }

    /// Parses the canonical `8-4-4-4-12` hex form of any UUID version, in either case.
    ///
    /// Returns `nil` for any other shape: wrong length, misplaced or missing dashes, non-hex characters.
    public init?(_ string: String) {
        let bytes = Array(string.utf8)
        guard bytes.count == Self.canonicalLength else {
            return nil
        }
        for (offset, byte) in bytes.enumerated() {
            let isValid = Self.dashOffsets.contains(offset) ? byte == UInt8(ascii: "-") : Self.isHexDigit(byte)
            guard isValid else {
                return nil
            }
        }
        guard let uuid = UUID(uuidString: string) else {
            return nil
        }
        self.uuid = uuid
    }

    /// Makes a new UUIDv7 whose 48-bit timestamp is `date` in whole milliseconds since the Unix epoch.
    ///
    /// The remaining 74 bits come from `generator`. Dates before the epoch use a zero timestamp.
    public static func makeV7(at date: Date, using generator: inout some RandomNumberGenerator) -> NoteID {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded(.down)
        let timestamp = milliseconds > 0 ? UInt64(min(milliseconds, Double(maxTimestamp))) : 0

        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0..<6 {
            bytes[index] = UInt8(truncatingIfNeeded: timestamp >> (8 * (5 - index)))
        }
        let high = generator.next()
        let low = generator.next()
        for index in 6..<16 {
            let word = index < 8 ? high : low
            bytes[index] = UInt8(truncatingIfNeeded: word >> (8 * (index % 8)))
        }
        bytes[6] = 0x70 | (bytes[6] & 0x0F)
        bytes[8] = 0x80 | (bytes[8] & 0x3F)

        let uuid = UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            )
        )
        return NoteID(uuid: uuid)
    }

    /// The lowercase canonical `8-4-4-4-12` form.
    public var description: String {
        uuid.uuidString.lowercased()
    }

    /// The last 8 hex characters, used to refer to a note briefly.
    public var shortID: String {
        String(description.suffix(8))
    }

    /// Whether the ID ends with `suffix`.
    ///
    /// Dashes in `suffix` are ignored and the comparison is case-insensitive. A suffix with fewer than 4 hex
    /// characters, or with anything other than hex characters and dashes, never matches.
    public func matches(suffix: String) -> Bool {
        guard let digits = Self.suffixDigits(suffix) else {
            return false
        }
        let ownDigits = description.utf8.filter { $0 != UInt8(ascii: "-") }
        return ownDigits.suffix(digits.count).elementsEqual(digits)
    }

    // Whether `text` has the shape of a suffix: at least 4 hex characters, dashes ignored, any case
    static func isSuffix(_ text: String) -> Bool {
        suffixDigits(text) != nil
    }

    private static let canonicalLength = 36
    private static let dashOffsets: Set<Int> = [8, 13, 18, 23]
    private static let minimumSuffixLength = 4
    private static let maxTimestamp: UInt64 = (1 << 48) - 1

    // The lowercase hex digits of a suffix-shaped `text`, or nil when it is not one
    private static func suffixDigits(_ text: String) -> [UInt8]? {
        let digits = text.lowercased().utf8.filter { $0 != UInt8(ascii: "-") }
        guard digits.count >= minimumSuffixLength, digits.allSatisfy(isHexDigit) else {
            return nil
        }
        return digits
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "f"),
            UInt8(ascii: "A")...UInt8(ascii: "F"):
            true
        default:
            false
        }
    }
}
