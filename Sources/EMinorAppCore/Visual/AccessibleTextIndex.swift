#if os(macOS)
    import EMinorCore
    import Foundation

    /// The accessible text of a whole note with the offset maps between it and the storage.
    ///
    /// Assistive apps address one string, so the lines of `AccessibleText` are joined, each symbol replaced by its
    /// label where the caller has one. It is built when assistive apps ask and the caller keeps it until the
    /// text, the revealed set or the mode changes.
    public struct AccessibleTextIndex {
        private struct Entry {
            let storage: NSRange
            let valueStart: Int
            let valueLength: Int
        }

        /// The text assistive apps read.
        public let value: String
        private let accessibleText: AccessibleText
        private let labels: [AccessibleText.Symbol: String]
        private let entries: [Entry]
        private let length: Int

        /// The index of `text` as `accessibleText` reads it. `label` names a symbol; a symbol without a label stays
        /// the placeholder character.
        public init(
            text: NSString,
            accessibleText: AccessibleText,
            label: (AccessibleText.Symbol) -> String?
        ) {
            var labels: [AccessibleText.Symbol: String] = [:]
            var entries: [Entry] = []
            var value = ""
            var valueLength = 0
            var position = 0
            repeat {
                let line = accessibleText.line(containing: position)
                var content = line.text
                if !line.placeholders.isEmpty {
                    content = Self.labelled(line, labels: &labels, label: label)
                }
                let contentLength = content.utf16.count
                entries.append(Entry(storage: line.storageRange, valueStart: valueLength, valueLength: contentLength))
                value += content
                valueLength += contentLength
                let next = NSMaxRange(line.storageRange)
                guard next > position else {
                    break
                }
                position = next
            } while position < text.length
            self.value = value
            self.accessibleText = accessibleText
            self.labels = labels
            self.entries = entries
            self.length = valueLength
        }

        /// The UTF-16 length of `value`.
        public var count: Int { length }

        /// The number of lines.
        public var lineCount: Int { entries.count }

        /// The line that holds an offset of `value`. An offset at the end belongs to the last line.
        public func line(containingValueOffset offset: Int) -> Int {
            var low = 0
            var high = entries.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if entries[middle].valueStart <= offset {
                    low = middle
                } else {
                    high = middle - 1
                }
            }
            return low
        }

        /// The range of a line in `value`. An index past the lines gives the last line.
        public func valueRange(ofLine index: Int) -> NSRange {
            let entry = entries[min(max(index, 0), entries.count - 1)]
            return NSRange(location: entry.valueStart, length: entry.valueLength)
        }

        /// The offset in `value` of a storage offset. An offset among hidden characters maps to the place they are
        /// hidden at.
        public func valueOffset(forStorage offset: Int) -> Int {
            let line = accessibleText.line(containing: offset)
            let entry = entries[lineIndex(ofStorage: line.storageRange.location)]
            let displayed = line.displayedOffset(forStorage: offset)
            return entry.valueStart + expanded(displayed, in: line)
        }

        /// The storage offset of an offset in `value`.
        public func storageOffset(forValue offset: Int) -> Int {
            let clamped = min(max(offset, 0), length)
            let entry = entries[line(containingValueOffset: clamped)]
            let line = accessibleText.line(containing: entry.storage.location)
            return line.storageOffset(forDisplayed: collapsed(clamped - entry.valueStart, in: line))
        }

        /// The range in `value` of a storage range.
        public func valueRange(forStorage range: NSRange) -> NSRange {
            let start = valueOffset(forStorage: range.location)
            let end = valueOffset(forStorage: NSMaxRange(range))
            return NSRange(location: start, length: max(0, end - start))
        }

        /// The storage range of a range in `value`.
        public func storageRange(forValue range: NSRange) -> NSRange {
            let start = storageOffset(forValue: range.location)
            let end = storageOffset(forValue: NSMaxRange(range))
            return NSRange(location: start, length: max(0, end - start))
        }

        private func lineIndex(ofStorage location: Int) -> Int {
            var low = 0
            var high = entries.count - 1
            while low < high {
                let middle = (low + high + 1) / 2
                if entries[middle].storage.location <= location {
                    low = middle
                } else {
                    high = middle - 1
                }
            }
            return low
        }

        private func labelLength(_ symbol: AccessibleText.Symbol) -> Int {
            labels[symbol]?.utf16.count ?? 1
        }

        private func expanded(_ displayed: Int, in line: AccessibleText.Line) -> Int {
            var shift = 0
            for placeholder in line.placeholders where placeholder.displayedOffset < displayed {
                shift += labelLength(placeholder.symbol) - 1
            }
            return displayed + shift
        }

        private func collapsed(_ offset: Int, in line: AccessibleText.Line) -> Int {
            var shift = 0
            for placeholder in line.placeholders {
                let start = placeholder.displayedOffset + shift
                if offset < start {
                    break
                }
                let end = start + labelLength(placeholder.symbol)
                if offset < end {
                    return placeholder.displayedOffset
                }
                shift += labelLength(placeholder.symbol) - 1
            }
            return offset - shift
        }

        private static func labelled(
            _ line: AccessibleText.Line,
            labels: inout [AccessibleText.Symbol: String],
            label: (AccessibleText.Symbol) -> String?
        ) -> String {
            let characters = Array(line.text.utf16)
            var result = [UInt16]()
            var nextPlaceholder = 0
            for (offset, unit) in characters.enumerated() {
                guard nextPlaceholder < line.placeholders.count,
                    line.placeholders[nextPlaceholder].displayedOffset == offset
                else {
                    result.append(unit)
                    continue
                }
                let symbol = line.placeholders[nextPlaceholder].symbol
                nextPlaceholder += 1
                if labels[symbol] == nil, let name = label(symbol) {
                    labels[symbol] = name
                }
                if let name = labels[symbol] {
                    result.append(contentsOf: name.utf16)
                } else {
                    result.append(unit)
                }
            }
            return String(decoding: result, as: UTF16.self)
        }
    }
#endif
