import Foundation

extension SlashCommand {
    /// Code Block, Table and Horizontal Rule: blocks that take whole lines, placed by what precedes the trigger on
    /// its line.
    struct Insertion {
        let command: SlashCommand
        let trigger: NSRange
        let body: String

        private struct Site {
            let line: LineStructure.LineInfo
            // The setext underline that belongs to the line, after which a block must go
            let underline: LineStructure.LineInfo?
            let previousRole: LineStructure.Role?
            let ending: String
            let units: [UInt16]
            let bytes: [UInt8]
            let triggerStart: Int
        }

        private struct Containers {
            // The line's own text up to where the block's first line starts
            var firstPrefix = ""
            // The prefix of every other line of the block
            var continuation = ""
            // The quote markers alone, for the blank lines inside a quote
            var quoteText = ""
            var isOnlyPrefix = false
            var isBareTask = false
            var bulletMarker: Character?
        }

        func apply() -> Formatting.Outcome {
            let length = body.utf16.count
            var document = LineStructure.scan(body, through: trigger.location)
            guard let first = document.lineIndex(containing: trigger.location) else {
                return .unavailable
            }
            if document.lines[first].end < length {
                document = LineStructure.scan(body, through: document.lines[first].end)
            }
            guard let index = document.lineIndex(containing: trigger.location) else {
                return .unavailable
            }
            let line = document.lines[index]
            let isParagraph = line.role == .text || line.role == .continuation
            var underline: LineStructure.LineInfo?
            if isParagraph, index + 1 < document.lines.count, case .setextUnderline = document.lines[index + 1].role {
                underline = document.lines[index + 1]
            }
            let text = UTF16Text.substring(
                of: body,
                in: NSRange(location: line.start, length: line.contentEnd - line.start)
            )
            let site = Site(
                line: line,
                underline: underline,
                previousRole: index > 0 ? document.lines[index - 1].role : nil,
                ending: document.lineEnding,
                units: Array(text.utf16),
                bytes: Array(text.utf8),
                triggerStart: trigger.location - line.start
            )
            let containers = containers(of: site)
            if containers.isBareTask {
                return .unavailable
            }
            return build(site, containers)
        }

        // MARK: Containers

        private func containers(of site: Site) -> Containers {
            let prefix = site.line.prefix
            var result = Containers()
            let quoteEnd = prefix.quoteMarkers.last?.upperBound
            if let quoteEnd {
                result.quoteText = string(site.units, 0..<quoteEnd)
            }
            let before = Array(site.units[0..<site.triggerStart])
            if let item = prefix.item {
                let markerEnd = item.checkbox?.lowerBound ?? item.textStart
                let columns = item.indentColumns + LineStructure.columns(of: site.bytes[item.start..<markerEnd][...])
                result.firstPrefix = string(site.units, 0..<item.textStart)
                result.continuation = result.quoteText + String(repeating: " ", count: columns)
                result.isOnlyPrefix = site.triggerStart >= item.textStart && isBlank(before[item.textStart...])
                result.isBareTask = result.isOnlyPrefix && item.checkbox != nil
                if case .bullet(let marker) = item.kind {
                    result.bulletMarker = marker
                }
            } else if quoteEnd != nil {
                result.continuation = result.quoteText + " "
                result.firstPrefix = result.continuation
                result.isOnlyPrefix =
                    site.triggerStart >= prefix.contentStart && isBlank(before[prefix.contentStart...])
            } else {
                // A paragraph line inside a list item keeps its indentation, which holds it in the item
                let indent = site.line.isInList && prefix.leadingColumns < LineStructure.indentedCodeColumns
                let leading = before.prefix { $0 == 0x20 || $0 == 0x09 }
                result.continuation = indent ? String(decoding: leading, as: UTF16.self) : ""
                result.firstPrefix = result.continuation
                result.isOnlyPrefix = isBlank(before[...])
            }
            return result
        }

        // MARK: Building

        private struct Layout {
            var lines: [String]
            var caret: (line: Int, column: Int)?
            // The caret goes past the block and its line break, when nothing follows to hold it
            var isCaretAfterBlock = false
        }

        private func build(_ site: Site, _ containers: Containers) -> Formatting.Outcome {
            var layout = blockLines(site, containers)
            addTrailing(to: &layout, site, containers)
            return edits(for: layout, site, containers)
        }

        private func blockLines(_ site: Site, _ containers: Containers) -> Layout {
            let isOnLine = containers.isOnlyPrefix
            let continuation = containers.continuation
            let first = isOnLine ? containers.firstPrefix : continuation
            var layout: Layout
            switch command {
            case .codeBlock:
                layout = Layout(
                    lines: [first + "```", continuation, continuation + "```"],
                    caret: (1, continuation.utf16.count)
                )
            case .table:
                layout = Layout(
                    lines: [first + "|  |  |", continuation + "| --- | --- |", continuation + "|  |  |"],
                    caret: (0, first.utf16.count + 2)
                )
            default:
                let rule = isOnLine && containers.bulletMarker == "-" ? "***" : "---"
                layout = Layout(lines: [first + rule])
            }
            if command != .codeBlock, !isOnLine || isBlankNeeded(above: site.previousRole) {
                layout.lines.insert(containers.quoteText, at: 0)
                layout.caret = layout.caret.map { ($0.line + 1, $0.column) }
            }
            return layout
        }

        private func addTrailing(to layout: inout Layout, _ site: Site, _ containers: Containers) {
            let length = body.utf16.count
            let last = site.underline ?? site.line
            let afterStart = NSMaxRange(trigger)
            let afterText = String(
                decoding: Array(site.units[(afterStart - site.line.start)...]).drop { $0 == 0x20 || $0 == 0x09 },
                as: UTF16.self
            )
            let nextIsText = last.end < length && !isBlankLine(at: last.end)
            let continuation = containers.continuation
            let blank = containers.quoteText
            switch command {
            case .horizontalRule:
                if !afterText.isEmpty {
                    layout.lines += [continuation, continuation + afterText]
                    layout.caret = (layout.lines.count - 2, continuation.utf16.count)
                } else if nextIsText {
                    layout.lines.append(continuation)
                    layout.caret = (layout.lines.count - 1, continuation.utf16.count)
                } else if last.end > last.contentEnd || last.end < length {
                    layout.isCaretAfterBlock = true
                } else {
                    layout.lines.append(continuation)
                    layout.caret = (layout.lines.count - 1, continuation.utf16.count)
                }
            case .table:
                if !afterText.isEmpty {
                    layout.lines += [blank, continuation + afterText]
                } else if nextIsText {
                    layout.lines.append(blank)
                }
            default:
                if !afterText.isEmpty {
                    layout.lines.append(continuation + afterText)
                }
            }
        }

        private func edits(for layout: Layout, _ site: Site, _ containers: Containers) -> Formatting.Outcome {
            let last = site.underline ?? site.line
            let joined = layout.lines.joined(separator: site.ending)
            let terminator = last.end - last.contentEnd
            let caretOffset: Int
            if layout.isCaretAfterBlock {
                caretOffset = joined.utf16.count + terminator
            } else if let caret = layout.caret {
                let before = layout.lines[0..<caret.line].reduce(0) { $0 + $1.utf16.count + site.ending.utf16.count }
                caretOffset = before + caret.column
            } else {
                caretOffset = joined.utf16.count
            }

            if containers.isOnlyPrefix {
                let edit = TextEdit(
                    range: NSRange(location: site.line.start, length: site.line.contentEnd - site.line.start),
                    replacement: joined
                )
                let offset = site.line.start + caretOffset
                return .edit(EditResult(edits: [edit], selection: NSRange(location: offset, length: 0)))
            }
            let removalStart = site.line.start + beforeBlankCount(site)
            let inserted = site.ending + joined
            let removed = NSRange(location: removalStart, length: site.line.contentEnd - removalStart)
            let prefixLength = site.ending.utf16.count
            if let underline = site.underline {
                let edits = [
                    TextEdit(range: removed, replacement: ""),
                    TextEdit(range: NSRange(location: underline.contentEnd, length: 0), replacement: inserted),
                ]
                let start = underline.contentEnd - removed.length
                let offset = start + prefixLength + caretOffset
                return .edit(EditResult(edits: edits, selection: NSRange(location: offset, length: 0)))
            }
            let edit = TextEdit(range: removed, replacement: inserted)
            let offset = removalStart + prefixLength + caretOffset
            return .edit(EditResult(edits: [edit], selection: NSRange(location: offset, length: 0)))
        }

        // Where the line's text ends, once the blanks before the trigger go too
        private func beforeBlankCount(_ site: Site) -> Int {
            var end = site.triggerStart
            while end > 0, site.units[end - 1] == 0x20 || site.units[end - 1] == 0x09 {
                end -= 1
            }
            return end
        }

        private func isBlankNeeded(above role: LineStructure.Role?) -> Bool {
            guard let role else {
                return false
            }
            return role == .text || role == .continuation || role.isTable
        }

        private func isBlankLine(at offset: Int) -> Bool {
            let nsBody = body as NSString
            let line = nsBody.lineRange(for: NSRange(location: offset, length: 0))
            for position in line.location..<NSMaxRange(line) {
                switch nsBody.character(at: position) {
                case 0x20, 0x09, 0x0A, 0x0D, 0x3E:
                    continue
                default:
                    return false
                }
            }
            return true
        }

        private func isBlank(_ units: ArraySlice<UInt16>) -> Bool {
            units.allSatisfy { $0 == 0x20 || $0 == 0x09 }
        }

        private func string(_ units: [UInt16], _ range: Range<Int>) -> String {
            String(decoding: units[range], as: UTF16.self)
        }
    }
}
