#if os(macOS)
    import EMinorCore

    /// Converts between the switcher's tag field text and tags.
    enum TagListInput {
        /// The words of the field that are not valid tags.
        struct InvalidTags: Error, Equatable {
            /// Every invalid word as typed, in order.
            let names: [String]
        }

        /// Parses space-separated tags; a leading `#` is optional. Empty input means no tags. Duplicates are kept
        /// for `NoteDocument.setTags` to remove.
        static func parse(_ text: String) -> Result<[Tag], InvalidTags> {
            var tags: [Tag] = []
            var invalid: [String] = []
            for word in text.split(whereSeparator: \.isWhitespace) {
                do {
                    tags.append(try Tag(String(word)))
                } catch {
                    invalid.append(String(word))
                }
            }
            return invalid.isEmpty ? .success(tags) : .failure(InvalidTags(names: invalid))
        }

        /// The tags as written, joined with single spaces.
        static func text(for tags: [Tag]) -> String {
            tags.map(\.name).joined(separator: " ")
        }
    }
#endif
