import Foundation

extension MarkdownStyler {
    /// A cheap upper bound on how deeply a body can nest blocks and inlines.
    ///
    /// The parser and the tree walk recurse once per nesting level, so a crafted or pasted body that nests thousands
    /// of levels overflows the stack of the thread that styles it. Bodies above the limit are left unstyled.
    enum NestingLimit {
        static let maximumDepth = 64

        static func isExceeded(by bytes: [UInt8]) -> Bool {
            var scan = LineScan()
            var lineStart = 0
            while lineStart <= bytes.count {
                var lineEnd = lineStart
                while lineEnd < bytes.count, bytes[lineEnd] != UInt8(ascii: "\n") {
                    lineEnd += 1
                }
                if scan.exceeds(line: bytes[lineStart..<lineEnd]) {
                    return true
                }
                lineStart = lineEnd + 1
            }
            return false
        }

        private struct LineScan {
            private var openers: [UInt8] = []
            private var brackets = 0

            // Inline nesting is tracked per paragraph, so a blank line starts over
            mutating func exceeds(line: ArraySlice<UInt8>) -> Bool {
                if line.allSatisfy({ Line.isSpaceOrTab($0) || $0 == UInt8(ascii: "\r") }) {
                    openers.removeAll(keepingCapacity: true)
                    brackets = 0
                    return false
                }
                let contentStart = Self.blockDepth(of: line)
                if contentStart.depth > NestingLimit.maximumDepth {
                    return true
                }
                return scanInlines(line[contentStart.index...])
            }

            // Counts quote and list markers at the start of the line, plus the indentation that nests lists
            private static func blockDepth(of line: ArraySlice<UInt8>) -> (depth: Int, index: Int) {
                var index = line.startIndex
                var columns = 0
                var depth = 0
                var hasListMarker = false
                while index < line.endIndex {
                    let byte = line[index]
                    if byte == UInt8(ascii: " ") {
                        columns += 1
                    } else if byte == UInt8(ascii: "\t") {
                        columns += 4
                    } else if byte == UInt8(ascii: ">") {
                        depth += 1
                    } else if let markerEnd = listMarkerEnd(in: line, at: index) {
                        depth += 1
                        hasListMarker = true
                        index = markerEnd - 1
                    } else {
                        break
                    }
                    index += 1
                }
                return (depth + (hasListMarker ? columns / 2 : 0), index)
            }

            private static func listMarkerEnd(in line: ArraySlice<UInt8>, at start: Int) -> Int? {
                var position = start
                let first = line[start]
                if first == UInt8(ascii: "-") || first == UInt8(ascii: "+") || first == UInt8(ascii: "*") {
                    position += 1
                } else {
                    while position < line.endIndex, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(line[position]) {
                        position += 1
                    }
                    guard position > start, position < line.endIndex,
                        line[position] == UInt8(ascii: ".") || line[position] == UInt8(ascii: ")")
                    else {
                        return nil
                    }
                    position += 1
                }
                guard position == line.endIndex || Line.isSpaceOrTab(line[position]) else {
                    return nil
                }
                return position
            }

            // Treats every delimiter run that can open as nesting until a run that can close takes it off again,
            // which never undercounts what the parser nests
            private mutating func scanInlines(_ line: ArraySlice<UInt8>) -> Bool {
                var index = line.startIndex
                while index < line.endIndex {
                    let byte = line[index]
                    switch byte {
                    case UInt8(ascii: "["):
                        brackets += 1
                        index += 1
                        if openers.count + brackets > NestingLimit.maximumDepth {
                            return true
                        }
                    case UInt8(ascii: "]"):
                        brackets = max(brackets - 1, 0)
                        index += 1
                    case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"):
                        var runEnd = index
                        while runEnd < line.endIndex, line[runEnd] == byte {
                            runEnd += 1
                        }
                        let previous = index > line.startIndex ? line[index - 1] : nil
                        let next = runEnd < line.endIndex ? line[runEnd] : nil
                        let canClose = previous.map { !Self.isBlank($0) } ?? false
                        let canOpen = next.map { !Self.isBlank($0) } ?? false
                        if canClose, openers.last == byte {
                            openers.removeLast()
                        } else if canOpen {
                            openers.append(byte)
                            if openers.count + brackets > NestingLimit.maximumDepth {
                                return true
                            }
                        }
                        index = runEnd
                    default:
                        index += 1
                    }
                }
                return false
            }

            private static func isBlank(_ byte: UInt8) -> Bool {
                Line.isSpaceOrTab(byte) || byte == UInt8(ascii: "\r")
            }
        }
    }
}
