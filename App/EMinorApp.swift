import SwiftUI

@main
struct EMinorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra(isInserted: Bindable(delegate.controller).isStatusItemInserted) {
            MenuBarContent(controller: delegate.controller)
        } label: {
            Image(systemName: "music.note")
                .accessibilityLabel(String(localized: "E Minor"))
        }
        .menuBarExtraStyle(.menu)
    }
}
