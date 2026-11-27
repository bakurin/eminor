import AppKit

@MainActor
enum NotesFolderPicker {
    static func pick(startingAt suggestion: URL) -> URL? {
        let openPanel = makePanel(startingAt: suggestion)
        return openPanel.runModal() == .OK ? openPanel.url : nil
    }

    static func pick(startingAt suggestion: URL, in window: NSWindow) async -> URL? {
        let openPanel = makePanel(startingAt: suggestion)
        let response = await openPanel.beginSheetModal(for: window)
        return response == .OK ? openPanel.url : nil
    }

    private static func makePanel(startingAt suggestion: URL) -> NSOpenPanel {
        let openPanel = NSOpenPanel()
        openPanel.title = String(localized: "Choose Notes Folder")
        openPanel.prompt = String(localized: "Choose")
        openPanel.message = String(localized: "Notes are stored as Markdown files in this folder.")
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.directoryURL = suggestion
        return openPanel
    }
}
