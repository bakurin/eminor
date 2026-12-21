import EMinorAppCore
import EMinorCore
import SwiftUI

struct PanelSettingsView: View {
    let controller: SettingsController
    let openConfigFile: () async -> String?

    private static let opacityRange =
        Double(UserSettings.inactiveOpacityRange.lowerBound)...Double(UserSettings.inactiveOpacityRange.upperBound)
    private static let opacityStep = 5.0
    private static let sliderWidth: CGFloat = 160
    private static let percentWidth: CGFloat = 44

    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @State private var errorMessage: String?
    @State private var draftOpacity = UserSettings.defaultInactiveOpacity
    @State private var writesInFlight = 0

    var body: some View {
        SettingsPane(
            controller: controller,
            errorMessage: errorMessage,
            isDisabled: controller.access != .editable,
            openConfigFile: { Task { errorMessage = await openConfigFile() } }
        ) {
            Toggle(
                String(localized: "Keep the panel above other windows"),
                isOn: Binding(
                    get: { controller.settings.isAlwaysOnTop },
                    set: { value in
                        Task {
                            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                                try await controller.setAlwaysOnTop(value)
                            }
                        }
                    }
                )
            )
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
            Toggle(
                String(localized: "Hide scroll bars"),
                isOn: Binding(
                    get: { controller.settings.hidesScrollBars },
                    set: { value in
                        Task {
                            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                                try await controller.setHidesScrollBars(value)
                            }
                        }
                    }
                )
            )
            Toggle(
                String(localized: "Show format bar"),
                isOn: Binding(
                    get: { controller.settings.showsFormatBar },
                    set: { value in
                        Task {
                            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                                try await controller.setShowsFormatBar(value)
                            }
                        }
                    }
                )
            )
            opacitySlider
        }
        .onChange(of: controller.settings.inactiveOpacity, initial: true) {
            resyncDraftWhenIdle()
        }
    }

    private var opacitySlider: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(String(localized: "Opacity when inactive")) {
                HStack {
                    Slider(
                        value: Binding(
                            get: { Double(draftOpacity) },
                            set: { value in writeOpacity(Int(value.rounded())) }
                        ),
                        in: Self.opacityRange,
                        step: Self.opacityStep
                    )
                    .frame(width: Self.sliderWidth)
                    Text("\(draftOpacity)%")
                        .monospacedDigit()
                        .frame(width: Self.percentWidth, alignment: .trailing)
                }
            }
            if reducesTransparency {
                Text(String(localized: "The panel stays opaque because Reduce transparency is on in System Settings."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // Writing on each step previews the result in the panel without a second channel to it
    private func writeOpacity(_ value: Int) {
        guard value != draftOpacity else {
            return
        }
        draftOpacity = value
        writesInFlight += 1
        Task {
            let failure = await SettingsChange.perform { () async throws(SettingsChangeError) in
                try await controller.setInactiveOpacity(value)
            }
            // A later successful step must not hide the error of an earlier failed one
            if let failure {
                errorMessage = failure
            }
            writesInFlight -= 1
            resyncDraftWhenIdle()
        }
    }

    private func resyncDraftWhenIdle() {
        if writesInFlight == 0 {
            draftOpacity = controller.settings.inactiveOpacity
        }
    }
}
