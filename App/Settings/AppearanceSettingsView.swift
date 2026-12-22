import EMinorAppCore
import EMinorCore
import SwiftUI

struct AppearanceSettingsView: View {
    let controller: SettingsController
    let fontMenu: FontMenuModel
    let openConfigFile: () async -> String?

    @State private var errorMessage: String?
    @State private var draft = ""
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        SettingsPane(
            controller: controller,
            errorMessage: errorMessage,
            isDisabled: controller.access != .editable,
            openConfigFile: { Task { errorMessage = await openConfigFile() } }
        ) {
            Picker(
                String(localized: "Theme"),
                selection: binding(\.appearance, write: controller.setAppearance)
            ) {
                ForEach(Appearance.allCases, id: \.self) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            Picker(
                String(localized: "Text font"),
                selection: binding(\.textFont, write: controller.setTextFont)
            ) {
                let items = textFontItems
                ForEach(items.system, id: \.self) { item in
                    Text(item.title).tag(item.font)
                }
                Divider()
                ForEach(items.families, id: \.self) { item in
                    Text(item.title).tag(item.font)
                }
            }
            Picker(
                String(localized: "Code font"),
                selection: binding(\.codeFont, write: controller.setCodeFont)
            ) {
                let items = codeFontItems
                ForEach(items.system, id: \.self) { item in
                    Text(item.title).tag(item.font)
                }
                Divider()
                ForEach(items.families, id: \.self) { item in
                    Text(item.title).tag(item.font)
                }
            }
            LabeledContent(String(localized: "Font size")) {
                HStack {
                    TextField(String(localized: "Font size"), text: $draft)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 48)
                        .focused($isFieldFocused)
                        .onSubmit(commitDraft)
                        .accessibilityLabel(String(localized: "Font size"))
                    Stepper(
                        String(localized: "Font size"),
                        value: stepperBinding,
                        in: UserSettings.fontSizeRange
                    )
                    .labelsHidden()
                }
            }
        }
        .onChange(of: controller.settings.fontSize, initial: true) { _, newValue in
            draft = String(newValue)
        }
        .onChange(of: isFieldFocused) { _, isFocused in
            if !isFocused {
                commitDraft()
            }
        }
    }

    private var textFontItems: (system: [TextFontMenuItem], families: [TextFontMenuItem]) {
        let items = fontMenu.textItems(current: controller.settings.textFont)
        return (items.filter(\.isSystem), items.filter { !$0.isSystem })
    }

    private var codeFontItems: (system: [CodeFontMenuItem], families: [CodeFontMenuItem]) {
        let items = fontMenu.codeItems(current: controller.settings.codeFont)
        return (items.filter(\.isSystem), items.filter { !$0.isSystem })
    }

    private var stepperBinding: Binding<Int> {
        Binding(
            get: { controller.settings.fontSize },
            set: { value in store(fontSize: value) }
        )
    }

    private func binding<Value: Sendable>(
        _ keyPath: KeyPath<UserSettings, Value>,
        write: @escaping (Value) async throws(SettingsChangeError) -> Void
    ) -> Binding<Value> {
        Binding(
            get: { controller.settings[keyPath: keyPath] },
            set: { value in
                Task {
                    errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                        try await write(value)
                    }
                }
            }
        )
    }

    private func commitDraft() {
        let current = controller.settings.fontSize
        guard let value = Int(draft.trimmingCharacters(in: .whitespaces)),
            UserSettings.fontSizeRange.contains(value)
        else {
            draft = String(current)
            return
        }
        if value != current {
            store(fontSize: value)
        }
    }

    private func store(fontSize: Int) {
        Task {
            errorMessage = await SettingsChange.perform { () async throws(SettingsChangeError) in
                try await controller.setFontSize(fontSize)
            }
            draft = String(controller.settings.fontSize)
        }
    }
}

extension Appearance {
    fileprivate var title: String {
        switch self {
        case .system:
            String(localized: "System")
        case .light:
            String(localized: "Light")
        case .dark:
            String(localized: "Dark")
        }
    }
}

extension TextFontMenuItem {
    fileprivate var title: String {
        switch self {
        case .systemProportional:
            String(localized: "System Proportional")
        case .systemMonospaced:
            String(localized: "System Monospaced")
        case .family(let name):
            name
        case .missingFamily(let name):
            String(localized: "\(name) (not installed)")
        }
    }
}

extension CodeFontMenuItem {
    fileprivate var title: String {
        switch self {
        case .systemMonospaced:
            String(localized: "System Monospaced")
        case .family(let name):
            name
        case .missingFamily(let name):
            String(localized: "\(name) (not installed)")
        }
    }
}
