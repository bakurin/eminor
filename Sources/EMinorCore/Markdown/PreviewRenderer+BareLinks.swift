import Foundation

extension PreviewRenderer.Collector {
    // Scans the display string itself, so entities and escapes are already decoded and the destination matches
    // what the reader sees
    mutating func addBareLinks(in appended: String, startingAt start: Int) {
        guard linkDepth == 0 else {
            return
        }
        guard BareLinkScanner.mayContainLink(appended.utf8) else {
            return
        }
        let found = BareLinkScanner.links(in: Array(appended.utf8)[...])
        guard !found.isEmpty else {
            return
        }
        // The scanner returns ordered, non-overlapping links, so their bounds are ascending
        let bounds = found.flatMap { [$0.range.lowerBound, $0.range.upperBound] }
        let converted = TextOffsets(appended).utf16Offsets(forSortedUTF8Offsets: bounds)
        for (index, link) in found.enumerated() {
            let lower = start + converted[2 * index]
            let upper = start + converted[2 * index + 1]
            guard upper > lower else {
                continue
            }
            let range = NSRange(location: lower, length: upper - lower)
            spans.append(StyleRun(range: range, kinds: .link))
            links.append(LinkSpan(range: range, destination: link.destination))
        }
    }
}
