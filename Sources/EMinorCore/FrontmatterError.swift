/// Why a frontmatter block is invalid.
///
/// Line numbers start at 1 with the opening `---`, not counting a byte-order mark. A note with invalid frontmatter
/// can still be read and its body edited, but its metadata cannot be changed.
public enum FrontmatterError: Error, Equatable, Sendable {
    /// What is wrong with a known key's value.
    public enum Reason: Equatable, Sendable {
        /// `id` is not a canonical UUID.
        case invalidID
        /// `created` or `updated` is not a supported timestamp.
        case invalidTimestamp
        /// An item of `tags` is not a valid tag.
        case invalidTag(TagError)
        /// A `tags` flow list does not fit on its key line.
        case multilineFlowList
        /// `pinned` is not `true` or `false` spelled in lower case, capitalised or upper case.
        case invalidBoolean
        /// The value has no supported form, such as an unterminated quote or a list where a scalar is expected.
        case malformedValue
    }

    /// A key appears more than once; `line` is its second occurrence.
    case duplicateKey(String, line: Int)
    /// An indented line, such as an indented comment, comes before the first key.
    case valueBeforeFirstKey(line: Int)
    /// A non-indented line is neither a key, a comment, a list item nor blank.
    case unexpectedLine(line: Int)
    /// A known key's value does not match its expected form; `line` is the key's line.
    case invalidValue(key: String, line: Int, reason: Reason)
}
