import Foundation

// One summary per indexed note path and the owner of every id. An owner keeps its id while it stays indexed and
// still carries that id; otherwise the id passes at once to the preferred remaining carrier. The first scan is the
// same rule applied to an index without owners, so a Finder copy never takes the id from a note already seen
struct NoteIndex: Sendable {
    private var entries: [NotePath: NoteSummary] = [:]
    private var carriers: [NoteID: Set<NotePath>] = [:]
    private var owners: [NoteID: NotePath] = [:]
    private var pathsByCollisionKey: [String: Set<NotePath>] = [:]

    func summaries() -> [NoteSummary] {
        entries.keys.sorted().compactMap(summary(at:))
    }

    func summary(at path: NotePath) -> NoteSummary? {
        guard let entry = entries[path] else {
            return nil
        }
        let isOwner = entry.frontmatterID.map { owners[$0] == path } ?? false
        return entry.assigningOwnership(isOwner)
    }

    func path(for id: NoteID) -> NotePath? {
        owners[id]
    }

    // Indexed paths that name the same file as `path` on a case-insensitive, normalising file system
    func spellings(of path: NotePath) -> [NotePath] {
        pathsByCollisionKey[Self.collisionKey(of: path)]?.sorted() ?? []
    }

    mutating func replaceAll(with summaries: [NoteSummary]) {
        entries = [:]
        carriers = [:]
        pathsByCollisionKey = [:]
        for summary in summaries {
            insertEntry(summary)
        }
        for id in Set(owners.keys).union(carriers.keys) {
            settleOwner(of: id)
        }
    }

    mutating func upsert(_ summary: NoteSummary) {
        let previousID = removeEntry(at: summary.path)
        insertEntry(summary)
        settleOwner(of: previousID)
        settleOwner(of: summary.frontmatterID)
    }

    mutating func remove(_ path: NotePath) {
        settleOwner(of: removeEntry(at: path))
    }

    // The same file under a new path, after a move or a change of spelling; ownership travels with it
    mutating func move(from source: NotePath, to summary: NoteSummary) {
        let sourceID = removeEntry(at: source)
        let replacedID = removeEntry(at: summary.path)
        insertEntry(summary)
        if let sourceID, owners[sourceID] == source, summary.frontmatterID == sourceID {
            owners[sourceID] = summary.path
        }
        settleOwner(of: sourceID)
        settleOwner(of: replacedID)
        settleOwner(of: summary.frontmatterID)
    }

    private mutating func insertEntry(_ summary: NoteSummary) {
        entries[summary.path] = summary
        if let id = summary.frontmatterID {
            carriers[id, default: []].insert(summary.path)
        }
        pathsByCollisionKey[Self.collisionKey(of: summary.path), default: []].insert(summary.path)
    }

    // Returns the id the removed entry carried, so the caller can settle its owner
    private mutating func removeEntry(at path: NotePath) -> NoteID? {
        guard let entry = entries.removeValue(forKey: path) else {
            return nil
        }
        let key = Self.collisionKey(of: path)
        pathsByCollisionKey[key]?.remove(path)
        if pathsByCollisionKey[key]?.isEmpty == true {
            pathsByCollisionKey[key] = nil
        }
        guard let id = entry.frontmatterID else {
            return nil
        }
        carriers[id]?.remove(path)
        if carriers[id]?.isEmpty == true {
            carriers[id] = nil
        }
        return id
    }

    private mutating func settleOwner(of id: NoteID?) {
        guard let id else {
            return
        }
        if let owner = owners[id], entries[owner]?.frontmatterID == id {
            return
        }
        let candidates = (carriers[id] ?? []).compactMap { entries[$0] }
        owners[id] = candidates.min(by: Self.isPreferredOwner)?.path
    }

    // Finder copies keep the frontmatter and the modification time, so they tie on effective `created`; the copy's
    // later birth time breaks the tie, and the path keeps the choice deterministic when nothing else differs
    private static func isPreferredOwner(_ lhs: NoteSummary, over rhs: NoteSummary) -> Bool {
        if lhs.created != rhs.created {
            return lhs.created < rhs.created
        }
        switch (lhs.attributes.birth, rhs.attributes.birth) {
        case (let lhsBirth?, let rhsBirth?) where lhsBirth != rhsBirth:
            return lhsBirth < rhsBirth
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            return lhs.path < rhs.path
        }
    }

    private static func collisionKey(of path: NotePath) -> String {
        Slug.collisionKey(path.description)
    }
}
