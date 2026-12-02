import Foundation

/// How the text of a table column is aligned.
public enum PreviewColumnAlignment: Equatable, Sendable {
    case leading
    case center
    case trailing
}

/// A table of a preview.
public struct PreviewTable: Equatable, Sendable {
    /// One cell of a table.
    public struct Cell: Equatable, Sendable {
        public let text: String
        /// Runs over `text`, covering all of it.
        public let runs: [StyleRun]
        /// Links over `text`.
        public let links: [LinkSpan]

        public init(text: String, runs: [StyleRun], links: [LinkSpan]) {
            self.text = text
            self.runs = runs
            self.links = links
        }
    }

    /// One alignment per column; a column without one in the source is `leading`.
    public let alignments: [PreviewColumnAlignment]
    /// The rows of cells; the first row is the header.
    public let rows: [[Cell]]

    public init(alignments: [PreviewColumnAlignment], rows: [[Cell]]) {
        self.alignments = alignments
        self.rows = rows
    }

    /// The rows with tab-separated cells, one row per line; line breaks inside a cell become spaces.
    var plainText: String {
        rows.map { row in
            row.map { $0.text.replacingOccurrences(of: PreviewDocument.lineBreak, with: " ") }.joined(separator: "\t")
        }.joined(separator: "\n")
    }
}
