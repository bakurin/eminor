import Foundation

extension LineStructure {
    /// What a line is within the lines above it. A container's prefix (quote markers, an item marker) is read first,
    /// so the role names the block inside the container.
    enum Role: Equatable {
        case blank
        case text
        // A line that joins the paragraph above, including a line an item or a numbered item cannot interrupt it with
        case continuation
        case heading
        case setextUnderline(Int)
        case thematicBreak
        case fenceOpen
        case fenceContent
        case fenceClose
        case indentedCode
        case tableHeader
        case tableDelimiter
        case tableBody
        case definition
        // A line of an HTML block, which is raw text to the editor
        case htmlBlock

        var isCode: Bool {
            switch self {
            case .fenceOpen, .fenceContent, .fenceClose, .indentedCode:
                true
            default:
                false
            }
        }

        var isHTML: Bool { self == .htmlBlock }

        /// Code and HTML blocks, where no command or key rule acts
        var isLiteral: Bool { isCode || isHTML }

        /// Whether a line with this role belongs to the paragraph above it
        var joinsBlockAbove: Bool {
            switch self {
            case .continuation, .setextUnderline:
                true
            default:
                false
            }
        }

        var isTable: Bool {
            switch self {
            case .tableHeader, .tableDelimiter, .tableBody:
                true
            default:
                false
            }
        }
    }

    struct LineInfo {
        /// UTF-16 offsets: where the line starts, where its content ends and where the next line starts
        let start: Int
        let contentEnd: Int
        let end: Int
        /// The same positions as UTF-8 offsets
        let utf8Start: Int
        let utf8End: Int
        var prefix: Prefix
        var role: Role
        var isInList: Bool
        var listID: Int?
        /// An empty item marker that a paragraph above swallows, so it is no item to the parser; an editing key still
        /// treats it as one
        var blockedItem: ItemMarker?

        /// The item this line starts, for the editing keys
        var keyItem: ItemMarker? {
            prefix.item ?? (isInList ? blockedItem : nil)
        }
    }

    struct CodeBlock: Equatable {
        let lines: ClosedRange<Int>
        let isFenced: Bool
        let closingFenceLine: Int?
    }

    struct LinkReferenceDefinition: Equatable {
        /// The label as written between the brackets
        let label: String
        let lines: ClosedRange<Int>
        /// Per line, the UTF-16 range from the definition's text (after the container prefix) to the line's content end
        let parts: [NSRange]
        /// The same ranges as UTF-8 offsets
        let utf8Parts: [Range<Int>]
    }

    struct Document {
        private(set) var lines: [LineInfo] = []
        private(set) var definitions: [LinkReferenceDefinition] = []

        mutating func append(_ line: LineInfo) {
            lines.append(line)
        }

        mutating func append(_ definition: LinkReferenceDefinition) {
            definitions.append(definition)
        }

        var lineEnding: String {
            guard let line = lines.first(where: { $0.end > $0.contentEnd }) else {
                return "\n"
            }
            return line.end - line.contentEnd == 2 ? "\r\n" : "\n"
        }

        func lineIndex(containing offset: Int) -> Int? {
            var low = 0
            var high = lines.count - 1
            var found: Int?
            while low <= high {
                let middle = (low + high) / 2
                if lines[middle].start <= offset {
                    found = middle
                    low = middle + 1
                } else {
                    high = middle - 1
                }
            }
            guard let found, offset <= lines[found].end else {
                return nil
            }
            return found
        }

        /// The fenced or indented code block that holds the line; `nil` when the line is not code. An unclosed fence
        /// runs to the last line read, which is the end of the note.
        func codeBlock(around index: Int) -> CodeBlock? {
            guard lines.indices.contains(index), lines[index].role.isCode else {
                return nil
            }
            if lines[index].role == .indentedCode {
                var first = index
                while first > 0, isIndentedCodeOrBlank(first - 1, after: true) {
                    first -= 1
                }
                var last = index
                while last + 1 < lines.count, isIndentedCodeOrBlank(last + 1, after: false) {
                    last += 1
                }
                return CodeBlock(lines: first...last, isFenced: false, closingFenceLine: nil)
            }
            var first = index
            while lines[first].role != .fenceOpen {
                first -= 1
            }
            var last = first
            while last + 1 < lines.count, lines[last].role != .fenceClose, lines[last + 1].role.isCode,
                lines[last + 1].role != .fenceOpen
            {
                last += 1
            }
            return CodeBlock(
                lines: first...last,
                isFenced: true,
                closingFenceLine: lines[last].role == .fenceClose ? last : nil
            )
        }

        /// The first and last non-blank line of the list that holds the line
        func listBounds(around index: Int) -> ClosedRange<Int>? {
            guard lines.indices.contains(index), let id = lines[index].listID else {
                return nil
            }
            var first = index
            while first > 0, lines[first - 1].listID == id {
                first -= 1
            }
            var last = index
            while last + 1 < lines.count, lines[last + 1].listID == id {
                last += 1
            }
            while lines[last].role == .blank {
                last -= 1
            }
            while lines[first].role == .blank {
                first += 1
            }
            return first...last
        }

        /// From the header row to the last row of the table that holds the line
        func tableBounds(around index: Int) -> ClosedRange<Int>? {
            guard lines.indices.contains(index), lines[index].role.isTable else {
                return nil
            }
            var first = index
            while lines[first].role != .tableHeader {
                first -= 1
            }
            var last = index
            while last + 1 < lines.count, lines[last + 1].role.isTable, lines[last + 1].role != .tableHeader {
                last += 1
            }
            return first...last
        }

        private func isIndentedCodeOrBlank(_ index: Int, after isLookingUp: Bool) -> Bool {
            if lines[index].role == .indentedCode {
                return true
            }
            guard lines[index].role == .blank else {
                return false
            }
            // Blank lines belong to the block only between code lines
            var probe = index
            let step = isLookingUp ? -1 : 1
            while lines.indices.contains(probe), lines[probe].role == .blank {
                probe += step
            }
            return lines.indices.contains(probe) && lines[probe].role == .indentedCode
        }
    }

    /// Reads the lines from the top of `body` through the line holding the UTF-16 `offset`, and on while a fence, a
    /// table or a list that it opens or continues is still open, so the bounds around the line are known.
    ///
    /// With `stopsAfterBlock`, it reads on instead until the line after the paragraph, fence or table that holds the
    /// line, so the roles of the lines that belong to the block are known.
    static func scan(_ body: String, through offset: Int, stopsAfterBlock: Bool = false) -> Document {
        var scanner = Scanner(body: body, stopsAfter: offset, stopsAfterBlock: stopsAfterBlock)
        return scanner.run()
    }

    /// The link reference definitions anywhere in `body`, where a paragraph could start.
    static func linkReferenceDefinitions(in body: String) -> [LinkReferenceDefinition] {
        var scanner = Scanner(body: body, stopsAfter: nil)
        return scanner.run().definitions
    }
}
