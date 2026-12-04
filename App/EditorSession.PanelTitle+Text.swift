import EMinorAppCore
import Foundation

extension EditorSession.PanelTitle {
    var text: String {
        switch self {
        case .empty:
            ""
        case .newNote:
            String(localized: "New Note")
        case .text(let title):
            title
        }
    }
}
