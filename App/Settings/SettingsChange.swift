import EMinorAppCore

enum SettingsChange {
    // Returns the message to show when the change was not stored
    @MainActor
    static func perform(_ operation: () async throws(SettingsChangeError) -> Void) async -> String? {
        do {
            try await operation()
            return nil
        } catch {
            return error.text
        }
    }
}
