import Testing

@testable import EMinorCore

struct SettingKeyTests {
    @Test func rawValuesAreTheSpecKeys() {
        #expect(
            SettingKey.allCases.map(\.rawValue) == [
                "notesDir", "hotkey", "appearance", "fontSize", "hideOnDeactivate", "editorFont",
                "alwaysOnTop", "inactiveOpacity", "hideScrollBars",
                "openNotesIn", "formatBar",
            ]
        )
    }
}
