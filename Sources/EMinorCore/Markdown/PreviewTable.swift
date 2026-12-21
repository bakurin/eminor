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
        /// The displayed text; a line break inside the cell is `PreviewDocument.lineBreak`.
        public let text: String
        /// Runs over `text`, covering all of it.
        public let runs: [StyleRun]
        /// Links over `text`.
        public let links: [LinkSpan]

        /// A cell whose `runs` cover all of `text`.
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
        rows.indices.map(plainText(ofRow:)).joined(separator: "\n")
    }

    func plainText(ofRow index: Int) -> String {
        rows[index].map { $0.text.replacingOccurrences(of: PreviewDocument.lineBreak, with: " ") }
            .joined(separator: "\t")
    }
}
