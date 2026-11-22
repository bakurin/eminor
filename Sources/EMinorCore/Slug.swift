import Foundation

/// Filename slugs for new notes.
public enum Slug {
    /// Makes the slug for a new note titled `title`, without an extension.
    ///
    /// The result is NFC, lowercase, made of letters, numbers and single `-` separators, at most 80 bytes of UTF-8,
    /// and never a reserved device name. A title without letters or numbers yields `createdAt` in `timeZone` as
    /// `YYYY-MM-DD-HHMMSS`.
    public static func make(title: String, createdAt: Date, timeZone: TimeZone) -> String {
        var slug = truncated(dashed(normalised(title)))
        if slug.isEmpty {
            slug = timestamp(createdAt, in: timeZone)
        }
        if reservedNames.contains(slug) {
            slug += "-note"
        }
        return slug
    }

    /// The names to try, in order, for a new file based on `slug`: `slug`, `slug-2`, `slug-3`, …
    ///
    /// The sequence is lazy and unbounded; callers take candidates until one is free.
    public static func candidates(for slug: String) -> some Sequence<String> {
        (1...).lazy.map { number in
            number == 1 ? slug : "\(slug)-\(number)"
        }
    }

    /// The form of `filename` used to detect clashes: NFC and lowercase.
    ///
    /// Two filenames clash when their keys have identical bytes, matching how case-insensitive, normalising file
    /// systems such as APFS treat names.
    public static func collisionKey(_ filename: String) -> String {
        normalised(filename)
    }

    private static let maximumByteCount = 80

    private static let reservedNames: Set<String> = {
        var names: Set<String> = ["con", "prn", "aux", "nul"]
        for number in 1...9 {
            names.insert("com\(number)")
            names.insert("lpt\(number)")
        }
        return names
    }()

    // Lowercasing an NFC string can leave it non-NFC, so composition runs last
    private static func normalised(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().precomposedStringWithCanonicalMapping
    }

    private static func dashed(_ text: String) -> String {
        var result = ""
        var isPendingDash = false
        for character in text {
            guard CharacterClass.isLetterOrNumber(character) else {
                isPendingDash = !result.isEmpty
                continue
            }
            if isPendingDash {
                result.append("-")
                isPendingDash = false
            }
            result.append(character)
        }
        return result
    }

    private static func truncated(_ slug: String) -> String {
        guard slug.utf8.count > maximumByteCount else {
            return slug
        }
        var result = ""
        var byteCount = 0
        for character in slug {
            byteCount += character.utf8.count
            guard byteCount <= maximumByteCount else {
                break
            }
            result.append(character)
        }
        while result.hasSuffix("-") {
            result.removeLast()
        }
        return result
    }

    private static func timestamp(_ date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Whole seconds first, so a time just before a second boundary is never rounded up
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: Timestamp.truncated(date)
        )
        // Calendar returns every requested component; the fallback only satisfies the optional type
        func padded(_ value: Int?, _ width: Int) -> String {
            Timestamp.padded(value ?? 0, width)
        }
        let day = [padded(parts.year, 4), padded(parts.month, 2), padded(parts.day, 2)].joined(separator: "-")
        let clock = padded(parts.hour, 2) + padded(parts.minute, 2) + padded(parts.second, 2)
        return "\(day)-\(clock)"
    }
}
