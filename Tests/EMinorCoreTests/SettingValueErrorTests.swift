import Testing

@testable import EMinorCore

struct SettingValueErrorTests {
    @Test(arguments: SettingKey.allCases)
    func invalidValueMapsToInvalidArgument(key: SettingKey) {
        #expect(SettingValueError.invalidValue(key).code == "invalid_argument")
    }
}
