import EMinorCore
import Foundation

// The path rather than the title identifies a note, because titles can repeat and contain anything
enum ListLine {
    private static let missingID = "--------"

    static func format(_ summary: NoteSummary, timeZone: TimeZone) -> String {
        let shortID = summary.id?.shortID ?? missingID
        let updated = LocalTime.format(summary.updated, in: timeZone)
        let folderPrefix = summary.path.folder.isEmpty ? "" : summary.path.folder + "/"
        return "\(shortID)  \(updated)  \(folderPrefix)\(summary.path.filenameStem)"
    }
}
