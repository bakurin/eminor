import Foundation

extension LocalInlineStructure {
    // A piece of a note's text, re-indented so it parses on its own, and how its offsets map back to the note.
    struct ParseSlice {
        // A run of the slice's text that was copied from the note unchanged, in UTF-16 offsets
        struct Segment {
            let sliceStart: Int
            let noteStart: Int
            let length: Int
        }

        static let empty = ParseSlice()

        // The lines, then a blank line and the definitions of the reference links they use
        private(set) var text = ""
        // The UTF-16 length of the part of `text` that comes from the lines
        private(set) var bodyLength = 0
        private var segments: [Segment] = []

        private init() {}

        init(body: String, document: LineStructure.Document, lines range: ClosedRange<Int>) {
            let infos = document.lines[range]
            guard let firstInfo = infos.first, let lastInfo = infos.last else {
                return
            }
            let utf8 = body.utf8
            let from = utf8.index(utf8.startIndex, offsetBy: firstInfo.utf8Start)
            let to = utf8.index(utf8.startIndex, offsetBy: lastInfo.utf8End)
            let region = Array(utf8[from..<to])
            let stripColumns = Self.leadingColumns(of: region[...])
            var bytes: [UInt8] = []
            var sliceLength = 0
            for info in infos {
                let lineStart = info.utf8Start - firstInfo.utf8Start
                let lineEnd = info.utf8End - firstInfo.utf8Start
                let (kept, synthetic) = Self.strip(region, lineStart..<lineEnd, columns: stripColumns)
                bytes.append(contentsOf: repeatElement(UInt8(ascii: " "), count: synthetic))
                bytes.append(contentsOf: region[kept])
                let removed = kept.lowerBound - lineStart
                segments.append(
                    Segment(
                        sliceStart: sliceLength + synthetic,
                        noteStart: info.start + removed,
                        length: info.end - info.start - removed
                    )
                )
                sliceLength += synthetic + info.end - info.start - removed
            }
            guard let sliceText = String(validating: bytes, as: UTF8.self) else {
                segments = []
                return
            }
            text = sliceText
            bodyLength = sliceLength
            appendDefinitions(of: body, skipping: range, bytes: bytes)
        }

        // `element` with its ranges in the note's offsets
        func mapped(_ element: VisualElement) -> VisualElement {
            VisualElement(
                kind: element.kind,
                range: mapped(element.range),
                markerRanges: element.markerRanges.map(mapped),
                contentRange: mapped(element.contentRange),
                textStart: element.textStart.map { noteOffset($0, isEnd: false) },
                showsSource: element.showsSource,
                id: element.id
            )
        }

        private func mapped(_ range: NSRange) -> NSRange {
            let start = noteOffset(range.location, isEnd: false)
            let end = noteOffset(range.location + range.length, isEnd: true)
            return NSRange(location: start, length: max(0, end - start))
        }

        // An end that falls on a line's start belongs to the line before it, so the whitespace stripped from the
        // next line stays outside the range
        private func noteOffset(_ offset: Int, isEnd: Bool) -> Int {
            guard let firstSegment = segments.first else {
                return offset
            }
            var low = 0
            var high = segments.count
            while low < high {
                let middle = (low + high) / 2
                let reaches = isEnd ? segments[middle].sliceStart < offset : segments[middle].sliceStart <= offset
                if reaches {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            guard low > 0 else {
                return firstSegment.noteStart
            }
            let segment = segments[low - 1]
            let inside = offset - segment.sliceStart
            if inside <= segment.length {
                return segment.noteStart + inside
            }
            return low < segments.count ? segments[low].noteStart : segment.noteStart + segment.length
        }

        private static func leadingColumns(of bytes: ArraySlice<UInt8>) -> Int {
            LineStructure.columns(of: bytes.prefix(while: LineStructure.isBlankByte))
        }

        // Removes up to `columns` columns of leading whitespace; a tab that reaches past them becomes the spaces
        // that remain, so the text keeps its column
        private static func strip(
            _ bytes: [UInt8],
            _ line: Range<Int>,
            columns: Int
        ) -> (kept: Range<Int>, synthetic: Int) {
            var column = 0
            var index = line.lowerBound
            while index < line.upperBound, column < columns {
                let byte = bytes[index]
                let width: Int
                if byte == UInt8(ascii: " ") {
                    width = 1
                } else if byte == UInt8(ascii: "\t") {
                    width = LineStructure.tabStop - column % LineStructure.tabStop
                } else {
                    break
                }
                index += 1
                if column + width > columns {
                    return (index..<line.upperBound, column + width - columns)
                }
                column += width
            }
            return (index..<line.upperBound, 0)
        }
    }
}

extension LocalInlineStructure.ParseSlice {
    // Appends the note's definitions for the labels the slice mentions. They go after a blank line so they sit at the
    // top level, where a definition can start, whatever container the lines were in
    fileprivate mutating func appendDefinitions(of body: String, skipping lines: ClosedRange<Int>, bytes: [UInt8]) {
        let mentioned = Self.bracketedLabels(in: bytes)
        guard !mentioned.isEmpty else {
            return
        }
        let utf8 = body.utf8
        var budget = LocalInlineStructure.maxSliceBytes - bytes.count
        var appended = "\n"
        for definition in LineStructure.linkReferenceDefinitions(in: body)
        where mentioned.contains(Self.normalized(definition.label)) && definition.lines.overlaps(lines) == false {
            var parts: [String] = []
            for part in definition.utf8Parts {
                let from = utf8.index(utf8.startIndex, offsetBy: part.lowerBound)
                let to = utf8.index(utf8.startIndex, offsetBy: part.upperBound)
                guard let line = String(validating: Array(utf8[from..<to]), as: UTF8.self) else {
                    break
                }
                parts.append(line)
            }
            let entry = parts.joined(separator: "\n") + "\n"
            guard parts.count == definition.utf8Parts.count, entry.utf8.count <= budget else {
                continue
            }
            budget -= entry.utf8.count
            appended += entry
        }
        guard appended.count > 1 else {
            return
        }
        text += (text.hasSuffix("\n") ? "" : "\n") + appended
    }

    private static func bracketedLabels(in bytes: [UInt8]) -> Set<String> {
        var labels: Set<String> = []
        var open: Int?
        for (index, byte) in bytes.enumerated() {
            if byte == UInt8(ascii: "[") {
                open = index + 1
            } else if byte == UInt8(ascii: "]"), let start = open {
                if start < index, let label = String(validating: Array(bytes[start..<index]), as: UTF8.self) {
                    labels.insert(normalized(label))
                }
                open = nil
            }
        }
        return labels
    }

    // Labels match ignoring case and runs of whitespace
    private static func normalized(_ label: String) -> String {
        label.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
