import Foundation

/// A note file's text as an editable document: optional frontmatter and the body.
///
/// A document that was not modified serialises to exactly the text it was read from, and reading what was serialised
/// gives back the same body and metadata. Edits change only what actually changed; new and rewritten lines use the
/// file's line-ending style, taken from its first line break.
public struct NoteDocument: Sendable {
    public enum FrontmatterState: Sendable, Equatable {
        case absent
        case valid
        /// The block is kept unchanged; metadata reads as empty and cannot be edited.
        case invalid(FrontmatterError)
    }

    private enum Head: Sendable {
        case absent
        case valid(Frontmatter)
        /// The raw block, including the separator line when it has one.
        case invalid(FrontmatterError, text: String, hasSeparator: Bool)
    }

    private static let byteOrderMark: Unicode.Scalar = "\u{FEFF}"

    private let hasByteOrderMark: Bool
    private var head: Head
    private let lineEnding: LineEnding
    /// The body as serialised, with its original line breaks until it is assigned.
    private var rawBody: String
    /// `rawBody` with every line break as LF.
    private var bodyText: String

    /// Reads `bytes` as UTF-8 text, or returns `nil` when they are not valid UTF-8.
    init?(validating bytes: Data) {
        guard let text = String(validating: bytes, as: UTF8.self) else {
            return nil
        }
        self.init(text: text)
    }

    /// Reads `text`. Never fails: text that is not valid frontmatter is body, and an invalid block is kept as is.
    public init(text: String) {
        var content = Substring(text)
        hasByteOrderMark = text.unicodeScalars.first == Self.byteOrderMark
        if hasByteOrderMark {
            content = Substring(text.unicodeScalars.dropFirst())
        }
        lineEnding = LineEnding.style(of: content)

        let bodyStart: String.Index
        switch Frontmatter.parse(content) {
        case .absent:
            head = .absent
            bodyStart = content.startIndex
        case .valid(let frontmatter, let start):
            head = .valid(frontmatter)
            bodyStart = start
        case .invalid(let error, let start, let hasSeparator):
            head = .invalid(error, text: String(content[..<start]), hasSeparator: hasSeparator)
            bodyStart = start
        }
        rawBody = String(content[bodyStart...])
        bodyText = Self.withLFLineBreaks(rawBody)
    }

    public var frontmatterState: FrontmatterState {
        switch head {
        case .absent:
            .absent
        case .valid:
            .valid
        case .invalid(let error, _, _):
            .invalid(error)
        }
    }

    /// The known frontmatter values; empty unless the frontmatter is valid.
    public var metadata: NoteMetadata {
        guard case .valid(let frontmatter) = head else {
            return .empty
        }
        return NoteMetadata(
            id: frontmatter.id,
            created: frontmatter.created,
            updated: frontmatter.updated,
            tags: frontmatter.tags,
            isPinned: frontmatter.isPinned
        )
    }

    /// The text after the frontmatter and its separator line, with every line break shown as LF.
    ///
    /// Assigning text whose bytes equal the current body, as given or with its line breaks as LF, is not a change.
    /// Canonically equivalent text in another Unicode normalisation is a change. An assigned body is written with the
    /// file's line-ending style; every CRLF in it is a line break, so a lone CR that directly preceded a line break in
    /// the file is not kept.
    public var body: String {
        get { bodyText }
        set {
            guard !newValue.utf8.elementsEqual(bodyText.utf8) else {
                return
            }
            guard !Self.withLFLineBreaks(newValue).utf8.elementsEqual(bodyText.utf8) else {
                return
            }
            rawBody = Self.replacingLineBreaks(in: newValue, with: lineEnding)
            bodyText = Self.withLFLineBreaks(rawBody)
        }
    }

    /// The first body line with text after removing leading `#` characters and surrounding whitespace, else
    /// `fallback`.
    public func title(fallback: String) -> String {
        Self.title(ofBody: bodyText) ?? fallback
    }

    /// The title of `body`: its first line with text after removing leading `#` characters and surrounding
    /// whitespace, or `nil` when no line has text.
    ///
    /// The scan stops at the first such line, so it stays cheap on large bodies.
    public static func title(ofBody body: String) -> String? {
        for line in LineIterator(Substring(body)) {
            let text = line.content.trimmingWhitespace().drop(while: { $0 == "#" }).trimmingWhitespace()
            if !text.isEmpty {
                return String(text)
            }
        }
        return nil
    }

    /// Whether this is a conflict note: its frontmatter is valid and has a key named exactly `conflict-of`.
    ///
    /// The key's value is not interpreted.
    public var isConflictNote: Bool {
        guard case .valid(let frontmatter) = head else {
            return false
        }
        return frontmatter.hasField(named: Frontmatter.conflictOfKey)
    }

    /// Appends `text` to the end of the body, after a line break when the body is not empty and does not end with
    /// one.
    ///
    /// Appending to an empty body adds no line break first, and appending empty text is not a change. The existing body
    /// is kept byte for byte; the added line break and the line breaks in `text` are written as described for `body`.
    public mutating func appendToBody(_ text: String) {
        guard !text.isEmpty else {
            return
        }
        let needsLineBreak = !bodyText.isEmpty && bodyText.utf8.last != UInt8(ascii: "\n")
        rawBody += Self.replacingLineBreaks(in: (needsLineBreak ? "\n" : "") + text, with: lineEnding)
        bodyText = Self.withLFLineBreaks(rawBody)
    }

    /// Removes the tags equal to one in `removing`, then adds each tag in `adding` that is not already present, in
    /// order.
    ///
    /// Removing a tag does not remove the tags nested under it. A result with the same names, spelling and order as
    /// the current tags is not a change.
    ///
    /// - Throws: `NoteEditError.frontmatterInvalid` when the frontmatter is invalid; nothing is changed.
    public mutating func updateTags(adding: [Tag], removing: [Tag]) throws(NoteEditError) {
        var tags = metadata.tags.filter { !removing.contains($0) }
        for tag in adding where !tags.contains(tag) {
            tags.append(tag)
        }
        try setTags(tags)
    }

    /// Writes `tags` to the frontmatter without duplicates, keeping the first spelling.
    ///
    /// Setting the same names, spelling and order is not a change. A note without frontmatter gets a new block,
    /// unless `tags` is empty.
    ///
    /// - Throws: `NoteEditError.frontmatterInvalid` when the frontmatter is invalid; nothing is changed.
    public mutating func setTags(_ tags: [Tag]) throws(NoteEditError) {
        if case .absent = head, tags.isEmpty {
            return
        }
        var frontmatter = try editableFrontmatter()
        frontmatter.setTags(tags)
        head = .valid(frontmatter)
    }

    /// Pins or unpins the note: `pinned: true` is written, and unpinning removes the entry.
    ///
    /// A state that already matches is not a change. A note without frontmatter gets a new block, unless it is
    /// unpinned.
    ///
    /// - Throws: `NoteEditError.frontmatterInvalid` when the frontmatter is invalid; nothing is changed.
    public mutating func setPinned(_ pinned: Bool) throws(NoteEditError) {
        if case .absent = head, !pinned {
            return
        }
        var frontmatter = try editableFrontmatter()
        frontmatter.setPinned(pinned)
        head = .valid(frontmatter)
    }

    /// Sets the metadata a save writes; call it only when the note was actually modified.
    ///
    /// `updated` is set to `now` truncated to whole seconds. A missing `id` gets a new UUIDv7 with that same moment
    /// and bits from `random`. A missing `created` is set to `created`, or to `now` when that is `nil`. Existing `id`
    /// and `created` values are kept. A note without frontmatter gets a new block.
    ///
    /// - Throws: `NoteEditError.frontmatterInvalid` when the frontmatter is invalid; nothing is changed, and
    ///   `serialized()` still writes the block unchanged.
    public mutating func prepareForSave(
        now: Date,
        created: Date?,
        random: inout some RandomNumberGenerator
    ) throws(NoteEditError) {
        var frontmatter = try editableFrontmatter()
        let moment = Timestamp.truncated(now)
        if frontmatter.id == nil {
            frontmatter.setID(NoteID.makeV7(at: moment, using: &random))
        }
        if frontmatter.created == nil {
            frontmatter.setCreated(created ?? moment)
        }
        frontmatter.setUpdated(moment)
        head = .valid(frontmatter)
    }

    // Gives the note a new `id`; in existing frontmatter only the `id` line changes
    mutating func assignNewID(_ newID: NoteID) throws(NoteEditError) {
        var frontmatter = try editableFrontmatter()
        frontmatter.setID(newID)
        head = .valid(frontmatter)
    }

    // A copy to keep next to the original: a new `id`, a `created` when it has none and `conflict-of` naming the
    // original's `id`, empty when the original has none; a pin stays with the original
    func markedAsConflictCopy(newID: NoteID, conflictOf: NoteID?, created: Date) throws(NoteEditError) -> NoteDocument {
        var frontmatter = try editableFrontmatter()
        frontmatter.setID(newID)
        if frontmatter.created == nil {
            frontmatter.setCreated(created)
        }
        frontmatter.removePinned()
        frontmatter.setConflictOf(conflictOf?.description ?? "")
        var copy = self
        copy.head = .valid(frontmatter)
        return copy
    }

    /// The note file's text.
    ///
    /// A note without frontmatter whose body would read back as frontmatter, or as starting with a byte-order mark
    /// the file does not have, is written with an empty frontmatter block before the body.
    public func serialized() -> String {
        let byteOrderMark = hasByteOrderMark ? String(Self.byteOrderMark) : ""
        let headText: String
        let hasSeparator: Bool
        switch head {
        case .absent:
            guard bodyNeedsABlockInFront else {
                return byteOrderMark + rawBody
            }
            headText = Frontmatter.makeEmpty(lineEnding: lineEnding).text
            hasSeparator = true
        case .valid(let frontmatter):
            headText = frontmatter.text
            hasSeparator = frontmatter.separator != nil
        case .invalid(_, let text, let separator):
            headText = text
            hasSeparator = separator
        }
        var result = byteOrderMark + headText
        if !rawBody.isEmpty {
            // Keeps the block's last line from merging with the body
            if headText.utf8.last != UInt8(ascii: "\n") {
                result += lineEnding.text
            }
            // A blank first body line would otherwise be read back as the separator
            if !hasSeparator, Self.startsWithBlankLine(rawBody) {
                result += lineEnding.text
            }
        }
        return result + rawBody
    }

    // Only an assigned body can be true here: text that was read as body never reads back as anything else
    private var bodyNeedsABlockInFront: Bool {
        if !hasByteOrderMark, rawBody.unicodeScalars.first == Self.byteOrderMark {
            return true
        }
        if case .absent = Frontmatter.parse(Substring(rawBody)) {
            return false
        }
        return true
    }

    private func editableFrontmatter() throws(NoteEditError) -> Frontmatter {
        switch head {
        case .absent:
            .makeEmpty(lineEnding: lineEnding)
        case .valid(let frontmatter):
            frontmatter
        case .invalid:
            throw .frontmatterInvalid
        }
    }

    private static func startsWithBlankLine(_ text: String) -> Bool {
        var lines = LineIterator(Substring(text))
        return lines.next()?.isBlank == true
    }

    private static func withLFLineBreaks(_ text: String) -> String {
        replacingLineBreaks(in: text, with: .lf)
    }

    private static func replacingLineBreaks(in text: String, with ending: LineEnding) -> String {
        if ending == .lf, !text.utf8.contains(UInt8(ascii: "\r")) {
            return text
        }
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for line in LineIterator(Substring(text)) {
            result += line.content
            if line.ending != nil {
                result += ending.text
            }
        }
        return result
    }
}

extension StringProtocol {
    fileprivate func trimmingWhitespace() -> SubSequence {
        let start = firstIndex { !$0.isWhitespace } ?? endIndex
        let end = lastIndex { !$0.isWhitespace }.map(index(after:)) ?? start
        return self[start..<end]
    }
}
