import Foundation

/// A valid frontmatter block, kept as raw lines so that unchanged parts serialise to their original bytes.
struct Frontmatter: Sendable {
    enum Entry: Sendable, Equatable {
        /// A key line and its continuation lines.
        case field(name: String, lines: [Line])
        /// A blank or comment line outside any field.
        case trivia(Line)

        var fieldName: String? {
            guard case .field(let name, _) = self else {
                return nil
            }
            return name
        }

        var text: String {
            switch self {
            case .field(_, let lines):
                lines.map(\.text).joined()
            case .trivia(let line):
                line.text
            }
        }
    }

    enum ParseResult: Sendable {
        case absent
        case valid(Frontmatter, bodyStart: String.Index)
        /// The block from the start of the text up to `bodyStart` is to be kept unchanged; it ends with a separator
        /// line when `hasSeparator` is true.
        case invalid(FrontmatterError, bodyStart: String.Index, hasSeparator: Bool)
    }

    static let idKey = "id"
    static let createdKey = "created"
    static let updatedKey = "updated"
    static let tagsKey = "tags"
    static let pinnedKey = "pinned"
    static let conflictOfKey = "conflict-of"

    /// The file's style: the opening delimiter is the first line of the file, after an optional byte-order mark.
    private let lineEnding: LineEnding
    let opening: Line
    private(set) var entries: [Entry]
    let closing: Line
    /// The blank line directly after the closing delimiter, which does not belong to the body.
    private(set) var separator: Line?
    private(set) var id: NoteID?
    private(set) var created: Date?
    private(set) var updated: Date?
    /// Without duplicates; the first spelling wins.
    private(set) var tags: [Tag]
    private(set) var isPinned: Bool

    /// Finds and parses the frontmatter block at the start of `text`, which must not include a byte-order mark.
    static func parse(_ text: Substring) -> ParseResult {
        var lines = LineIterator(text)
        guard let opening = lines.next(), opening.content == delimiter, let lineEnding = opening.ending else {
            return .absent
        }
        let innerStart = lines.position
        var innerEnd = innerStart
        var closingLine: Line?
        var isBeforeFirstContent = true
        var hasCommentBeforeFirstKey = false
        while let line = lines.next() {
            if line.content == delimiter {
                closingLine = line
                break
            }
            if isBeforeFirstContent, !line.isBlank {
                if line.isComment {
                    hasCommentBeforeFirstKey = true
                } else {
                    // A body that starts with a thematic break must not be mistaken for frontmatter
                    guard keyLine(line.content) != nil else {
                        return .absent
                    }
                    isBeforeFirstContent = false
                }
            }
            innerEnd = lines.position
        }
        // A heading between two thematic breaks reads as a comment, so only a key line makes such a block frontmatter
        guard let closing = closingLine, !(isBeforeFirstContent && hasCommentBeforeFirstKey) else {
            return .absent
        }
        let inner = Array(LineIterator(text[innerStart..<innerEnd]))

        var separator: Line?
        var lookahead = lines
        if let next = lookahead.next(), next.isBlank {
            separator = next
            lines = lookahead
        }
        let bodyStart = lines.position

        do throws(FrontmatterError) {
            let numberedEntries = try makeEntries(from: inner)
            var frontmatter = Frontmatter(
                lineEnding: lineEnding,
                opening: opening,
                entries: numberedEntries.map(\.entry),
                closing: closing,
                separator: separator,
                id: nil,
                created: nil,
                updated: nil,
                tags: [],
                isPinned: false
            )
            try frontmatter.readKnownValues(numberedEntries)
            return .valid(frontmatter, bodyStart: bodyStart)
        } catch {
            return .invalid(error, bodyStart: bodyStart, hasSeparator: separator != nil)
        }
    }

    /// A block without entries and with one separator line, for a note that has no frontmatter yet.
    static func makeEmpty(lineEnding: LineEnding) -> Frontmatter {
        Frontmatter(
            lineEnding: lineEnding,
            opening: Line(delimiter, ending: lineEnding),
            entries: [],
            closing: Line(delimiter, ending: lineEnding),
            separator: Line("", ending: lineEnding),
            id: nil,
            created: nil,
            updated: nil,
            tags: [],
            isPinned: false
        )
    }

    /// The block's exact bytes: delimiters, entries and the separator line.
    var text: String {
        var result = opening.text
        for entry in entries {
            result += entry.text
        }
        result += closing.text
        if let separator {
            result += separator.text
        }
        return result
    }

    /// Whether a field's name has exactly the bytes of `name`.
    func hasField(named name: String) -> Bool {
        entries.contains { $0.fieldName?.utf8.elementsEqual(name.utf8) == true }
    }

    mutating func setID(_ newID: NoteID) {
        guard newID != id else {
            return
        }
        id = newID
        writeField(Self.idKey, value: newID.description)
    }

    /// Writes `date` truncated to whole seconds, unless that is already the stored value.
    mutating func setCreated(_ date: Date) {
        let value = Timestamp.truncated(date)
        guard value != created else {
            return
        }
        created = value
        writeField(Self.createdKey, value: Timestamp.format(value))
    }

    /// Writes `date` truncated to whole seconds, unless that is already the stored value.
    mutating func setUpdated(_ date: Date) {
        let value = Timestamp.truncated(date)
        guard value != updated else {
            return
        }
        updated = value
        writeField(Self.updatedKey, value: Timestamp.format(value))
    }

    /// Writes `newTags` without duplicates, keeping the first spelling, as a flow list; no tags remove the entry.
    /// Nothing changes when the result has the same names, spelling and order as the current tags.
    mutating func setTags(_ newTags: [Tag]) {
        let unique = Self.uniqued(newTags)
        guard !unique.elementsEqual(tags, by: { $0.name.utf8.elementsEqual($1.name.utf8) }) else {
            return
        }
        tags = unique
        if unique.isEmpty {
            entries.removeAll { $0.fieldName == Self.tagsKey }
        } else {
            writeField(Self.tagsKey, value: "[" + unique.map(\.name).joined(separator: ", ") + "]")
        }
    }

    /// Writes `pinned: true`, or removes the entry when `pinned` is false.
    /// Nothing changes when the state already matches, so a spelling such as `True` stays as written.
    mutating func setPinned(_ pinned: Bool) {
        guard pinned != isPinned else {
            return
        }
        isPinned = pinned
        if pinned {
            writeField(Self.pinnedKey, value: "true")
        } else {
            entries.removeAll { $0.fieldName == Self.pinnedKey }
        }
    }

    /// Removes the `pinned` entry whatever its value, unlike `setPinned(false)`, which keeps a `false` or empty one.
    mutating func removePinned() {
        isPinned = false
        entries.removeAll { $0.fieldName == Self.pinnedKey }
    }

    /// Writes `value` as the `conflict-of` field, replacing the one present; an empty value leaves the field empty.
    mutating func setConflictOf(_ value: String) {
        writeField(Self.conflictOfKey, value: value)
    }

    private static let delimiter = "---"
    private static let knownKeyOrder = [idKey, createdKey, updatedKey, tagsKey, pinnedKey]
    private static let forbiddenKeyStarts: Set<UInt8> = Set("#-'\"[{".utf8)

    /// Replaces the field's lines with a single `name: value` line, inserting the field when it is missing.
    private mutating func writeField(_ name: String, value: String) {
        let text = value.isEmpty ? "\(name):" : "\(name): \(value)"
        let field = Entry.field(name: name, lines: [Line(text, ending: lineEnding)])
        if let index = entries.firstIndex(where: { $0.fieldName == name }) {
            entries[index] = field
        } else {
            entries.insert(field, at: insertionIndex(for: name))
        }
    }

    /// Right after the last present known key that precedes `name` in the canonical order, else the top.
    private func insertionIndex(for name: String) -> Int {
        for preceding in Self.knownKeyOrder.prefix(while: { $0 != name }).reversed() {
            if let index = entries.firstIndex(where: { $0.fieldName == preceding }) {
                return index + 1
            }
        }
        return 0
    }

    /// The name and the text after the colon, when `content` is a key line.
    private static func keyLine(_ content: String) -> (name: String, value: Substring)? {
        let utf8 = content.utf8
        guard let first = utf8.first, !Line.isSpaceOrTab(first), !forbiddenKeyStarts.contains(first),
            let colon = utf8.firstIndex(of: UInt8(ascii: ":")), colon != utf8.startIndex
        else {
            return nil
        }
        let afterColon = utf8.index(after: colon)
        guard afterColon == utf8.endIndex || Line.isSpaceOrTab(utf8[afterColon]) else {
            return nil
        }
        return (String(Substring(utf8[..<colon])), Substring(utf8[afterColon...]))
    }

    private static func isListItem(_ line: Line) -> Bool {
        line.content == "-" || line.content.utf8.starts(with: "- ".utf8)
    }

    /// An entry with the line number it starts at and, for a field, the text after the colon of its key line.
    private typealias NumberedEntry = (entry: Entry, line: Int, value: Substring?)

    /// Groups the lines between the delimiters into entries.
    private static func makeEntries(from inner: [Line]) throws(FrontmatterError) -> [NumberedEntry] {
        var result: [NumberedEntry] = []
        var field: (name: String, lines: [Line], line: Int, value: Substring)?
        // Blank and comment lines after a field join it only when a continuation line follows them
        var pending: [(line: Line, number: Int)] = []
        // YAML compares keys by code points, so NFC and NFD spellings of a name are different keys
        var names: Set<[UInt8]> = []

        func flush() {
            if let field {
                result.append((.field(name: field.name, lines: field.lines), field.line, field.value))
            }
            result += pending.map { (.trivia($0.line), $0.number, nil) }
            field = nil
            pending = []
        }

        for (offset, line) in inner.enumerated() {
            // The opening delimiter is line 1
            let number = offset + 2
            if line.isBlank || (line.isComment && !line.isIndented) {
                if field == nil {
                    result.append((.trivia(line), number, nil))
                } else {
                    pending.append((line, number))
                }
            } else if line.isIndented || isListItem(line) {
                guard var current = field else {
                    throw .valueBeforeFirstKey(line: number)
                }
                current.lines += pending.map(\.line) + [line]
                field = current
                pending = []
            } else if let (name, value) = keyLine(line.content) {
                flush()
                guard names.insert(Array(name.utf8)).inserted else {
                    throw .duplicateKey(name, line: number)
                }
                field = (name, [line], number, value)
            } else {
                throw .unexpectedLine(line: number)
            }
        }
        flush()
        return result
    }

    private mutating func readKnownValues(_ numberedEntries: [NumberedEntry]) throws(FrontmatterError) {
        for (entry, number, value) in numberedEntries {
            guard case .field(let name, let lines) = entry, let value else {
                continue
            }
            let continuation = lines.dropFirst().filter { !$0.isBlank && !$0.isComment }
            func fail(_ reason: FrontmatterError.Reason) -> FrontmatterError {
                .invalidValue(key: name, line: number, reason: reason)
            }

            switch name {
            case Self.idKey:
                guard let text = try Self.scalar(value, continuation: continuation, error: fail(.malformedValue))
                else {
                    continue
                }
                guard let noteID = NoteID(text) else {
                    throw fail(.invalidID)
                }
                id = noteID
            case Self.createdKey, Self.updatedKey:
                guard let text = try Self.scalar(value, continuation: continuation, error: fail(.malformedValue))
                else {
                    continue
                }
                guard let date = Timestamp.parse(text) else {
                    throw fail(.invalidTimestamp)
                }
                if name == Self.createdKey {
                    created = date
                } else {
                    updated = date
                }
            case Self.tagsKey:
                tags = try Self.tags(value, continuation: continuation, fail: fail)
            case Self.pinnedKey:
                isPinned = try Self.pinned(value, continuation: continuation, fail: fail)
            default:
                continue
            }
        }
    }

    private static func scalar(
        _ value: Substring,
        continuation: [Line],
        error: FrontmatterError
    ) throws(FrontmatterError) -> String? {
        guard continuation.isEmpty else {
            throw error
        }
        switch FrontmatterValue.scalar(value) {
        case .empty:
            return nil
        case .value(let text):
            return text
        case .malformed:
            throw error
        }
    }

    private static func pinned(
        _ value: Substring,
        continuation: [Line],
        fail: (FrontmatterError.Reason) -> FrontmatterError
    ) throws(FrontmatterError) -> Bool {
        guard let text = try scalar(value, continuation: continuation, error: fail(.malformedValue)) else {
            return false
        }
        // A quoted value is a string, not a boolean
        let raw = FrontmatterValue.trimmed(FrontmatterValue.strippingComment(value))
        guard let first = raw.utf8.first, !FrontmatterValue.isQuote(first) else {
            throw fail(.invalidBoolean)
        }
        switch text {
        case "true", "True", "TRUE":
            return true
        case "false", "False", "FALSE":
            return false
        default:
            throw fail(.invalidBoolean)
        }
    }

    private static func tags(
        _ value: Substring,
        continuation: [Line],
        fail: (FrontmatterError.Reason) -> FrontmatterError
    ) throws(FrontmatterError) -> [Tag] {
        let items: [String]
        let flow = FrontmatterValue.trimmed(FrontmatterValue.strippingComment(value))
        if flow.hasPrefix("[") {
            guard flow.utf8.count >= 2, flow.hasSuffix("]") else {
                throw fail(continuation.isEmpty ? .malformedValue : .multilineFlowList)
            }
            guard continuation.isEmpty, let flowItems = FrontmatterValue.flowItems(flow) else {
                throw fail(.malformedValue)
            }
            items = flowItems
        } else {
            switch FrontmatterValue.scalar(value) {
            case .malformed:
                throw fail(.malformedValue)
            case .value(let text):
                guard continuation.isEmpty else {
                    throw fail(.malformedValue)
                }
                items = FrontmatterValue.words(text)
            case .empty:
                var blockItems: [String] = []
                for line in continuation {
                    guard let item = blockItem(line) else {
                        throw fail(.malformedValue)
                    }
                    blockItems += item
                }
                items = blockItems
            }
        }

        var result: [Tag] = []
        for item in items {
            do {
                result.append(try Tag(item))
            } catch {
                throw fail(.invalidTag(error))
            }
        }
        return uniqued(result)
    }

    /// `tags` without duplicates, keeping the first spelling.
    private static func uniqued(_ tags: [Tag]) -> [Tag] {
        var seen: Set<Tag> = []
        return tags.filter { seen.insert($0).inserted }
    }

    /// The item of a block-list line such as `  - work`: none for an empty item, `nil` when not an item.
    private static func blockItem(_ line: Line) -> [String]? {
        let text = FrontmatterValue.trimmed(FrontmatterValue.strippingComment(line.content[...]))
        if text == "-" {
            return []
        }
        guard text.utf8.starts(with: "- ".utf8) else {
            return nil
        }
        let item = FrontmatterValue.trimmed(Substring(text.utf8.dropFirst(2)))
        guard !item.isEmpty else {
            return []
        }
        return FrontmatterValue.unquoted(item).map { [$0] }
    }
}
