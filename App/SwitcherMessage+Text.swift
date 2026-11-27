import EMinorAppCore
import Foundation

extension SwitcherMessage {
    var text: String {
        switch self {
        case .createFailed:
            String(localized: "The note could not be created. Check that the notes folder is writable and try again.")
        }
    }
}
