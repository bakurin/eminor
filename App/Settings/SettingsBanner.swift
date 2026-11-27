import EMinorAppCore
import EMinorCore
import SwiftUI

struct SettingsBanner: View {
    let controller: SettingsController
    let openConfigFile: () -> Void

    var body: some View {
        let messages = messages
        if !messages.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                        Text(message)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Button(String(localized: "Open config file"), action: openConfigFile)
                    .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.yellow.opacity(0.25))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(messages.joined(separator: " "))
        }
    }

    private var messages: [String] {
        switch controller.access {
        case .unusable(.invalid):
            [String(localized: "The config file is not valid JSON. Settings cannot be changed until it is fixed.")]
        case .unusable(.unreadable):
            [String(localized: "The config file cannot be read. Settings cannot be changed until it is readable.")]
        case .readOnly:
            [ConfigFileMessages.newerVersionReadOnly]
        case .editable:
            controller.settings.warnings.map { AppWarning.settings($0).text }
        }
    }
}
