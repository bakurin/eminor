#if os(macOS)
    import EMinorCore
    import Foundation

    /// The text assistive apps read, built one line at a time.
    ///
    /// In Visual a line reads as drawn: hidden and left-out characters are gone, a bullet is the character that is
    /// drawn, and a symbol is one placeholder character (`placeholderCharacter`) that the caller replaces with its
    /// label. In Markdown a line is the storage. A line is built on demand and never the whole note, which would
    /// take over a second at 1 MiB.
    public struct AccessibleText {
        /// What a symbol is, so the app can name it.
        public enum Symbol: Hashable, Sendable {
            case checkbox(isChecked: Bool)
            case image
            case table
        }

        /// A symbol in the displayed text of a line.
        public struct Placeholder: Equatable, Sendable {
            /// The UTF-16 offset of the placeholder character in `Line.text`.
            public let displayedOffset: Int
            /// What the placeholder stands for.
            public let symbol: Symbol
        }

        /// One line of the note as assistive apps read it.
        public struct Line: Equatable, Sendable {
            fileprivate struct Piece: Equatable, Sendable {
                let storage: NSRange
                let displayedStart: Int
                let displayedLength: Int
                let isShown: Bool
            }

            /// The UTF-16 range of the line in the storage, including its line break.
            public let storageRange: NSRange
            /// The line as drawn, with `placeholderCharacter` where a symbol is.
            public let text: String
            /// The symbols that replace characters of the line, in order.
            public let placeholders: [Placeholder]
            private let pieces: [Piece]

            fileprivate init(storageRange: NSRange, text: String, placeholders: [Placeholder], pieces: [Piece]) {
                self.storageRange = storageRange
                self.text = text
                self.placeholders = placeholders
                self.pieces = pieces
            }

            /// The UTF-16 length of `text`.
            public var displayedLength: Int { text.utf16.count }

            /// The offset in `text` of a storage offset. An offset among hidden characters maps to the place they
            /// are hidden at, and one inside a symbol to its start.
            public func displayedOffset(forStorage offset: Int) -> Int {
                let clamped = min(max(offset, storageRange.location), NSMaxRange(storageRange))
                for piece in pieces where clamped < NSMaxRange(piece.storage) {
                    if piece.isShown {
                        return piece.displayedStart + clamped - piece.storage.location
                    }
                    return piece.displayedStart
                }
                return displayedLength
            }

            /// The storage offset of an offset in `text`: right after the character before it, so a place beside
            /// hidden markers maps to the side nearer the text it follows. Offset 0 is the start of the line.
            public func storageOffset(forDisplayed offset: Int) -> Int {
                guard offset > 0 else {
                    return storageRange.location
                }
                let clamped = min(offset, displayedLength)
                for piece in pieces where piece.displayedLength > 0 {
                    let end = piece.displayedStart + piece.displayedLength
                    guard clamped <= end else {
                        continue
                    }
                    if piece.isShown {
                        return piece.storage.location + clamped - piece.displayedStart
                    }
                    return NSMaxRange(piece.storage)
                }
                return NSMaxRange(storageRange)
            }
        }

        /// The cursor in a line.
        public struct CursorPosition: Equatable, Sendable {
            /// The line that holds the cursor.
            public let line: Line
            /// The UTF-16 offset in `line.text`.
            public let offset: Int
        }

        /// Stands for a symbol in `Line.text`.
        public static let placeholderCharacter: Character = "\u{FFFC}"

        private let mode: NoteOpenMode
        private let model: VisualModel
        private let text: NSString
        private let revealed: Set<VisualID>

        /// Assistive text over `text`, the text `model` follows, with the identities that show their source.
        public init(
            mode: NoteOpenMode,
            model: VisualModel,
            text: NSString,
            revealed: Set<VisualID> = []
        ) {
            self.mode = mode
            self.model = model
            self.text = text
            self.revealed = revealed
        }

        /// The line that holds a storage offset. An offset at the end of the text belongs to the last line.
        public func line(containing offset: Int) -> Line {
            let range = UTF16Text.lineRange(containing: offset, in: text)
            guard mode == .visual else {
                return sourceLine(range)
            }
            return visualLine(range)
        }

        /// The cursor at a storage offset as a place in its line.
        public func cursorPosition(atStorage offset: Int) -> CursorPosition {
            let line = line(containing: offset)
            return CursorPosition(line: line, offset: line.displayedOffset(forStorage: offset))
        }

        /// Whether the text assistive apps read changed because the revealed set did, so the app posts
        /// `valueChanged`.
        public static func readsDifferently(revealedBefore: Set<VisualID>, revealedAfter: Set<VisualID>) -> Bool {
            revealedBefore != revealedAfter
        }

        private func sourceLine(_ range: NSRange) -> Line {
            let content = text.substring(with: range)
            let piece = Line.Piece(
                storage: range,
                displayedStart: 0,
                displayedLength: range.length,
                isShown: true
            )
            return Line(storageRange: range, text: content, placeholders: [], pieces: [piece])
        }

        private func visualLine(_ range: NSRange) -> Line {
            var content = ""
            var placeholders: [Placeholder] = []
            var pieces: [Line.Piece] = []
            var displayed = 0
            var position = range.location
            while position < NSMaxRange(range) {
                let state = model.state(at: position, revealed: revealed)
                switch state {
                case .shown:
                    var end = position + 1
                    while end < NSMaxRange(range), model.state(at: end, revealed: revealed) == .shown {
                        end += 1
                    }
                    let piece = NSRange(location: position, length: end - position)
                    content += text.substring(with: piece)
                    pieces.append(
                        Line.Piece(
                            storage: piece,
                            displayedStart: displayed,
                            displayedLength: piece.length,
                            isShown: true
                        )
                    )
                    displayed += piece.length
                    position = end
                case .hidden, .leftOut, .collapsedLine:
                    var end = position + 1
                    while end < NSMaxRange(range), isNotDrawn(model.state(at: end, revealed: revealed)) {
                        end += 1
                    }
                    let piece = NSRange(location: position, length: end - position)
                    pieces.append(
                        Line.Piece(storage: piece, displayedStart: displayed, displayedLength: 0, isShown: false)
                    )
                    position = end
                case .substituted(let character):
                    let drawn = String(character)
                    content += drawn
                    pieces.append(
                        Line.Piece(
                            storage: NSRange(location: position, length: 1),
                            displayedStart: displayed,
                            displayedLength: drawn.utf16.count,
                            isShown: false
                        )
                    )
                    displayed += drawn.utf16.count
                    position += 1
                case .replaced(let symbol):
                    content.append(Self.placeholderCharacter)
                    placeholders.append(Placeholder(displayedOffset: displayed, symbol: Self.symbol(of: symbol)))
                    pieces.append(
                        Line.Piece(
                            storage: NSRange(location: position, length: 1),
                            displayedStart: displayed,
                            displayedLength: 1,
                            isShown: false
                        )
                    )
                    displayed += 1
                    position += 1
                }
            }
            return Line(storageRange: range, text: content, placeholders: placeholders, pieces: pieces)
        }

        private func isNotDrawn(_ state: CharacterState) -> Bool {
            switch state {
            case .hidden, .leftOut, .collapsedLine:
                true
            case .shown, .substituted, .replaced:
                false
            }
        }

        private static func symbol(of symbol: VisualSymbol) -> Symbol {
            switch symbol {
            case .checkbox(let checkbox):
                .checkbox(isChecked: checkbox.isChecked)
            case .image:
                .image
            case .grid:
                .table
            }
        }

    }
#endif
