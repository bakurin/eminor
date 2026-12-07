import Foundation

extension FolderStore {
    /// The indexed notes covered by `filter` and the query's tags that contain every text word of `query`.
    ///
    /// Each word may occur in the note's title or in its body, in any order, ignoring case and accents; frontmatter is
    /// not searched. A query without text words matches every covered note without reading it. A note that is gone
    /// since the last scan, is no longer a regular file or lies in a folder that became a symbolic link is left out;
    /// a note that cannot be read, is not downloaded or is not valid UTF-8 is matched on its title only. Works on
    /// the index, so call ``scan()`` first.
    ///
    /// - Returns: Notes whose title contains every word first, then newest effective `updated` first, then by path.
    /// - Throws: `StoreError` as ``summaries(matching:)`` for the filter's folder; `CancellationError` when the task
    ///   is cancelled.
    public func search(_ query: SearchQuery, filter: NoteFilter) async throws -> [SearchMatch] {
        let candidates = try summaries(matching: NoteFilter(folder: filter.folder, tags: filter.tags + query.tags))
        guard !query.words.isEmpty else {
            return candidates.map { SearchMatch(summary: $0, isTitleMatch: false, line: nil) }
        }
        var matches: [SearchMatch] = []
        for summary in candidates {
            try Task.checkCancellation()
            if let match = searchMatch(summary, words: query.words) {
                matches.append(match)
            }
        }
        // The candidates are already newest first, so keeping their order within each group completes the ranking
        return matches.filter(\.isTitleMatch) + matches.filter { !$0.isTitleMatch }
    }

    private func searchMatch(_ summary: NoteSummary, words: [String]) -> SearchMatch? {
        let body: String?
        switch searchedBody(at: summary.path) {
        case .missing:
            return nil
        case .unreadable:
            body = nil
        case .text(let text):
            body = text
        }
        let title = SearchText.folded(summary.title)
        var missingWords = words.filter { !SearchText.contains(word: $0, in: title) }
        let isTitleMatch = missingWords.isEmpty
        var line: String?
        // Words never contain a line break, so folding line by line finds the same words as folding the whole body and
        // lets the search stop as soon as the result is known
        for bodyLine in LineIterator(Substring(body ?? "")) {
            if missingWords.isEmpty, line != nil {
                break
            }
            let foldedLine = SearchText.folded(bodyLine.content)
            if line == nil, words.contains(where: { SearchText.contains(word: $0, in: foldedLine) }) {
                line = String(bodyLine.content)
            }
            missingWords.removeAll { SearchText.contains(word: $0, in: foldedLine) }
        }
        guard missingWords.isEmpty else {
            return nil
        }
        return SearchMatch(summary: summary, isTitleMatch: isTitleMatch, line: line)
    }

    // Checks each path without listing its folder, which canonicalising would do once per note. One note that cannot
    // be read must not fail the whole search, so read errors only take its body out of the match
    private func searchedBody(at path: NotePath) -> SearchedBody {
        do throws(StoreError) {
            try operations.checkFolder(path.folderComponents)
            guard try isNoteFile(path) else {
                return .missing
            }
            // The index may predate an eviction, so the file is checked now instead of trusting the summary
            guard contentAvailability.isContentLocal(at: operations.url(for: path)) else {
                return .unreadable
            }
            guard let data = try operations.read(path) else {
                return .missing
            }
            guard let text = String(validating: data, as: UTF8.self) else {
                return .unreadable
            }
            return .text(NoteDocument(text: text).body)
        } catch .invalidPath {
            return .missing
        } catch {
            return .unreadable
        }
    }
}

private enum SearchedBody {
    case missing
    case unreadable
    case text(String)
}
