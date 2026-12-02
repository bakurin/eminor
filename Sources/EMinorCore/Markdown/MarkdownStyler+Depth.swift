extension MarkdownStyler {
    /// Largest number of nested block containers (quote markers and list markers) a line may reach before parsing is
    /// skipped.
    ///
    /// Recursion over nested containers overflows even a 256 MiB stack at roughly 100k to 250k levels in a debug
    /// build. The cap sits far above anything a person writes and well below that point.
    static let maxContainerDepth = 20_000

    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// Returns whether any line opens more block containers than `maxContainerDepth`.
    ///
    /// `bytes` must be the bytes handed to the parser. One linear pass that reads only each line's leading container
    /// prefix, so it never depends on inline syntax. Only quote nesting overflows the stack, and a quote continues
    /// through its own marker on every line, so counting markers per line bounds it; indentation-continued list
    /// nesting parses without trouble at far larger depths.
    static func exceedsContainerDepth(_ bytes: [UInt8]) -> Bool {
        var index = bytes.starts(with: byteOrderMark) ? byteOrderMark.count : 0
        while index < bytes.count {
            var markers = 0
            while index < bytes.count {
                if Line.isSpaceOrTab(bytes[index]) {
                    index += 1
                    continue
                }
                guard let end = containerMarkerEnd(in: bytes, at: index) else {
                    break
                }
                markers += 1
                index = end
                if markers > maxContainerDepth {
                    return true
                }
            }
            while index < bytes.count, bytes[index] != UInt8(ascii: "\n") {
                index += 1
            }
            index += 1
        }
        return false
    }

    // The index after a quote marker, or after a bullet or ordered marker followed by a blank
    private static func containerMarkerEnd(in bytes: [UInt8], at index: Int) -> Int? {
        func isBlank(at position: Int) -> Bool {
            position < bytes.count && Line.isSpaceOrTab(bytes[position])
        }
        switch bytes[index] {
        case UInt8(ascii: ">"):
            return index + 1
        case UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+"):
            return isBlank(at: index + 1) ? index + 2 : nil
        case let byte where CharacterClass.isASCIIDigit(byte):
            var end = index
            while end < bytes.count, CharacterClass.isASCIIDigit(bytes[end]) {
                end += 1
            }
            guard end < bytes.count, bytes[end] == UInt8(ascii: ".") || bytes[end] == UInt8(ascii: ")"),
                isBlank(at: end + 1)
            else {
                return nil
            }
            return end + 2
        default:
            return nil
        }
    }
}
