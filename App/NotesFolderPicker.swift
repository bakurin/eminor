import AppKit

@MainActor
enum NotesFolderPicker {
    static func pick(startingAt suggestion: URL) -> URL? {
        let openPanel = NSOpenPanel()
        openPanel.title = String(localized: "Choose Notes Folder")
        openPanel.prompt = String(localized: "Choose")
        openPanel.message = String(localized: "Notes are stored as Markdown files in this folder.")
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.directoryURL = suggestion
        return openPanel.runModal() == .OK ? openPanel.url : nil
    }
}
