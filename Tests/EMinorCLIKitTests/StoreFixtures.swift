import EMinorCore
import EMinorTestSupport
import Foundation

// Summaries can only come from a store, so fixtures are written to disk and scanned
enum StoreFixtures {
    // 2000-01-01T00:00:00Z: a past modification time, so effective dates do not depend on the wall clock
    static let modified = Date(timeIntervalSince1970: 946_684_800)

    static func summaries(in root: URL) async throws -> [String: NoteSummary] {
        let store = FolderStore(
            root: root,
            now: { CLITestHarness.now },
            timeZone: { TimeZone.gmt },
            random: SeededGenerator(seed: 1)
        )
        try await store.scan()
        let summaries = await store.summaries()
        return Dictionary(uniqueKeysWithValues: summaries.map { ($0.path.description, $0) })
    }
}
