/// Rules for composing a note body from user input.
public enum NoteBody {
    private static let maximumHeadingLevel = 6

    /// `body` with `# title` in front of it, unless `body` already starts with a heading.
    ///
    /// `body` is returned unchanged when its first non-blank line is an ATX heading: one to six `#` at the very start
    /// of the line, followed by a space, a tab or the end of the line. Otherwise the result is `# title` and a line
    /// feed, followed, when `body` is not empty, by a blank line and `body`. `title` must not contain a line break.
    public static func withTitle(_ title: String, body: String) -> String {
        let firstContentLine = LineIterator(Substring(body)).first { !$0.isBlank }
        if let firstContentLine, isHeading(firstContentLine) {
            return body
        }
        let heading = "# \(title)\n"
        return body.isEmpty ? heading : heading + "\n" + body
    }

    private static func isHeading(_ line: Line) -> Bool {
        let bytes = line.content.utf8
        let level = bytes.prefix { $0 == UInt8(ascii: "#") }.count
        guard (1...maximumHeadingLevel).contains(level) else {
            return false
        }
        guard let next = bytes.dropFirst(level).first else {
            return true
        }
        return Line.isSpaceOrTab(next)
    }
}
