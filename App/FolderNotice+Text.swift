import EMinorAppCore
import Foundation

extension FolderNotice {
    var text: String {
        switch self {
        case .switchPending(let folder?):
            String(
                localized:
                    "The config file names the notes folder \(folder.lastPathComponent). It opens once the current note can be saved."
            )
        case .switchPending(nil):
            String(
                localized:
                    "The config file has no notes folder. The current one closes once the current note can be saved."
            )
        case .unusable(let folder):
            String(
                localized:
                    "The notes folder \(folder.lastPathComponent) named in the config file cannot be read. The previous folder stays open."
            )
        }
    }
}
