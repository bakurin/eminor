import EMinorAppCore
import SwiftUI

// The layout shared by the Settings tabs: the config file banner above a grouped form
struct SettingsPane<Content: View>: View {
    static var width: CGFloat {
        460
    }

    let controller: SettingsController
    let errorMessage: String?
    var isDisabled = false
    let openConfigFile: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            SettingsBanner(controller: controller, openConfigFile: openConfigFile)
            Form {
                content
                SettingsErrorText(message: errorMessage)
            }
            .formStyle(.grouped)
            .disabled(isDisabled)
        }
        .frame(width: Self.width)
    }
}
