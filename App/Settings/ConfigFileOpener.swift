import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
enum ConfigFileOpener {
    // Returns a message when the file could not be prepared or opened
    static func open(using controller: SettingsController) async -> String? {
        let url: URL
        do {
            url = try await controller.prepareConfigFileForOpening()
        } catch {
            return String(localized: "The config file could not be created.")
        }
        // A path that cannot be inspected is reported as unopenable, the same as one that is not a regular file
        let isRegularFile =
            (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        guard isRegularFile else {
            return String(localized: "The config file could not be opened.")
        }
        let workspace = NSWorkspace.shared
        let application =
            workspace.urlForApplication(toOpen: url)
            ?? workspace.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
        guard let application else {
            return String(localized: "No app is available to open the config file.")
        }
        do {
            try await workspace.open(
                [url],
                withApplicationAt: application,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } catch {
            return String(localized: "The config file could not be opened.")
        }
        return nil
    }
}
