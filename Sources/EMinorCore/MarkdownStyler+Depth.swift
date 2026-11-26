extension MarkdownStyler {
    /// Largest number of nested block containers (quote markers and list markers) a line may reach before parsing is
    /// skipped
    ///
    /// Recursion over nested containers overflows even a 256 MiB stack at roughly 100k to 250k levels in a debug
    /// build. The cap sits far above anything a person writes and well below that point
    static let maxContainerDepth = 20_000

    /// Returns whether any line opens more block containers than `maxContainerDepth`
    ///
    /// `bytes` must be the bytes handed to the parser. One linear pass that reads only each line's leading container
    /// prefix, so it never depends on inline syntax. Only quote nesting overflows the stack, and a quote continues
    /// through its own marker on every line, so counting markers per line bounds it; indentation-continued list
    /// nesting parses without trouble at far larger depths
    static func exceedsContainerDepth(_ bytes: [UInt8]) -> Bool {
        let space = UInt8(ascii: " ")
        let tab = UInt8(ascii: "\t")
        let newline = UInt8(ascii: "\n")
        let quote = UInt8(ascii: ">")
        var index = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        while index < bytes.count {
            var markers = 0
            scan: while index < bytes.count {
                switch bytes[index] {
                case space, tab:
                    index += 1
                case quote:
                    markers += 1
                    index += 1
                case UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+"):
                    guard index + 1 < bytes.count, bytes[index + 1] == space || bytes[index + 1] == tab else {
                        break scan
                    }
                    markers += 1
                    index += 2
                case UInt8(ascii: "0")...UInt8(ascii: "9"):
                    var end = index
                    while end < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[end]) {
                        end += 1
                    }
                    guard end < bytes.count, bytes[end] == UInt8(ascii: ".") || bytes[end] == UInt8(ascii: ")"),
                        end + 1 < bytes.count, bytes[end + 1] == space || bytes[end + 1] == tab
                    else {
                        break scan
                    }
                    markers += 1
                    index = end + 2
                default:
                    break scan
                }
                if markers > maxContainerDepth {
                    return true
                }
            }
            while index < bytes.count, bytes[index] != newline {
                index += 1
            }
            index += 1
        }
        return false
    }
}
