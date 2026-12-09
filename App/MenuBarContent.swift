import EMinorAppCore
import EMinorCore
import SwiftUI

struct MenuBarContent: View {
    let controller: AppController

    var body: some View {
        let model = controller.menuModel
        Button(showNotesTitle(hotkey: model.hotkey)) {
            controller.showNotes()
        }
        Button(String(localized: "New Note")) {
            controller.newNote()
        }
        if !model.pinnedNotes.isEmpty {
            Divider()
            noteButtons(model.pinnedNotes)
        }
        if !model.recentNotes.isEmpty {
            Divider()
            noteButtons(model.recentNotes)
        }
        Divider()
        Button(String(localized: "Open Notes Folder in Finder")) {
            controller.openNotesFolderInFinder()
        }
        .disabled(!controller.hasNotesFolder)
        Button(String(localized: "Settings…")) {
            controller.showSettings()
        }
        .keyboardShortcut(",")
        Menu(String(localized: "Tools")) {
            Button(String(localized: "Install Command-Line Tool…")) {
                controller.installCommandLineTool()
            }
            Button(String(localized: "Install Agent Skill…")) {
                controller.installAgentSkill()
            }
        }
        if !model.warnings.isEmpty {
            Divider()
            ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, warning in
                if case .conflictNotes = warning {
                    Button(warning.text) {
                        controller.showConflicts()
                    }
                } else {
                    Text(warning.text)
                }
            }
        }
        Divider()
        Menu(String(localized: "Help")) {
            Button(String(localized: "About E Minor")) {
                controller.showAbout()
            }
            Button(String(localized: "Documentation")) {
                controller.openDocumentation()
            }
        }
        Button(String(localized: "Quit")) {
            controller.quit()
        }
        .keyboardShortcut("q")
    }

    private func noteButtons(_ summaries: [NoteSummary]) -> some View {
        ForEach(summaries, id: \.path) { summary in
            Button(summary.title.isEmpty ? summary.path.filenameStem : summary.title) {
                controller.openNote(summary.path)
            }
        }
    }

    private func showNotesTitle(hotkey: Shortcut?) -> String {
        guard let hotkey else {
            return String(localized: "Show Notes")
        }
        return String(localized: "Show Notes (\(ShortcutGlyphs.string(for: hotkey)))")
    }
}
