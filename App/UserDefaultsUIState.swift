import EMinorAppCore
import Foundation

@MainActor
struct UserDefaultsUIState: UIStateStoring {
    private static let keyPrefix = "lastNote."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func lastNote(forFolder folderKey: String) -> String? {
        defaults.string(forKey: Self.keyPrefix + folderKey)
    }

    func setLastNote(_ value: String?, forFolder folderKey: String) {
        defaults.set(value, forKey: Self.keyPrefix + folderKey)
    }
}
