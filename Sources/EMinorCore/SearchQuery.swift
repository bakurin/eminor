/// A search query: text words every matching note must contain, and tags it must have.
public struct SearchQuery: Sendable {
    // Folded, so they compare directly with folded note text
    let words: [String]

    /// The tags a matching note must have.
    public let tags: [Tag]

    /// The text words as typed, joined with single spaces, or `nil` when the query has none. Accents-only words
    /// count, though they do not take part in matching.
    public let title: String?

    /// Parses `text`, split on whitespace.
    ///
    /// A word starting with `#` that is a valid tag (`#work`, `#work/clients`) is a tag; any other word, `#` alone or
    /// `#a.b` included, is text. Text words ignore case and accents; a word with nothing left once accents are
    /// ignored is dropped. Tags compare as tags do: case-insensitively, but accents count. A query without text words
    /// matches every note that has its tags.
    public init(_ text: String) {
        var words: [String] = []
        var tags: [Tag] = []
        var titleWords: [Substring] = []
        for word in text.split(whereSeparator: \.isWhitespace) {
            // A word that is not a valid tag is searched as text, so the reason it is invalid does not matter
            if word.hasPrefix("#"), let tag = try? Tag(String(word)) {
                tags.append(tag)
                continue
            }
            titleWords.append(word)
            let folded = SearchText.folded(word)
            if !folded.isEmpty {
                words.append(folded)
            }
        }
        self.words = words
        self.tags = tags
        title = titleWords.isEmpty ? nil : titleWords.joined(separator: " ")
    }

    /// Whether the query has neither text words nor tags, such as a blank query or one made only of accents. It
    /// matches every note.
    public var isEmpty: Bool {
        words.isEmpty && tags.isEmpty
    }
}
