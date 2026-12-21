import EMinorAppCore
import EMinorCore
import SwiftUI

struct GeneralSettingsView: View {
    let controller: SettingsController
    let loginItem: LoginItemModel
    let chooseFolder: () async -> FolderChoice?
    let openConfigFile: () async -> String?

    @State private var errorMessage: String?
    @State private var shortcutMessage: String?

    var body: some View {
        let settings = controller.settings
        SettingsPane(
            controller: controller,
            errorMessage: errorMessage,
            openConfigFile: { Task { errorMessage = await openConfigFile() } }
        ) {
            LabeledContent(String(localized: "Notes folder")) {
                VStack(alignment: .trailing, spacing: 6) {
                    Text(folderText(settings.notesDirectory))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    HStack {
                        Button(String(localized: "Choose…")) {
                            Task { errorMessage = await chooseFolder()?.failureText }
                        }
                        .disabled(controller.access != .editable)
                        Button(String(localized: "Show in Finder")) {
                            if let folder = settings.notesDirectory {
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            }
                        }
                        .disabled(settings.notesDirectory == nil)
                    }
                }
            }
            if let notice = controller.folderNotice {
                Text(notice.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LabeledContent(String(localized: "Global shortcut")) {
                HStack {
                    ShortcutRecorderView(controller: controller, isRecording: controller.isRecordingShortcut) {
                        shortcutMessage = $0
                    }
                    .frame(width: 150, height: 24)
                    .disabled(controller.access != .editable)
                    Button(String(localized: "Clear")) {
                        shortcutMessage = nil
                        Task { shortcutMessage = await controller.storeHotKey(nil) }
                    }
                    .disabled(controller.access != .editable || settings.hotkey == nil)
                }
            }
            SettingsErrorText(message: shortcutMessage)
            Toggle(
                String(localized: "Launch at login"),
                isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })
            )
            if let caption = loginItem.caption {
                HStack(alignment: .firstTextBaseline) {
                    Text(caption.text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if caption == .requiresApproval {
                        Spacer(minLength: 8)
                        Button(String(localized: "Open Login Items")) { loginItem.openSystemSettings() }
                            .controlSize(.small)
                    }
                }
            }
            Picker(
                String(localized: "Open notes in"),
                selection: Binding(
                    get: { settings.openNotesIn },
                    set: { value in
                        Task {
                            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                                try await controller.setOpenNotesIn(value)
                            }
                        }
                    }
                )
            ) {
                Text(String(localized: "Visual")).tag(NoteOpenMode.visual)
                Text(String(localized: "Markdown")).tag(NoteOpenMode.markdown)
            }
            .disabled(controller.access != .editable)
            LabeledContent(String(localized: "Config file")) {
                Button(String(localized: "Open config file")) {
                    Task { errorMessage = await openConfigFile() }
                }
            }
        }
    }

    private func folderText(_ folder: URL?) -> String {
        guard let folder else {
            return String(localized: "Not chosen")
        }
        return (folder.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }
}
