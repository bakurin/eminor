import EMinorAppCore
import SwiftUI

struct PanelSettingsView: View {
    let controller: SettingsController
    let openConfigFile: () async -> String?

    @State private var errorMessage: String?

    var body: some View {
        SettingsPane(
            controller: controller,
            errorMessage: errorMessage,
            isDisabled: controller.access != .editable,
            openConfigFile: { Task { errorMessage = await openConfigFile() } }
        ) {
            Toggle(
                String(localized: "Hide the panel when another app becomes active"),
                isOn: Binding(
                    get: { controller.settings.hidesOnDeactivate },
                    set: { value in
                        Task {
                            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                                try await controller.setHidesOnDeactivate(value)
                            }
                        }
                    }
                )
            )
        }
    }
}
