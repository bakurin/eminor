import Foundation
import Testing

@testable import EMinorCore

struct ConfigErrorTests {
    @Test(arguments: [
        (ConfigError.invalidJSON, "config_invalid"),
        (.notAnObject, "config_invalid"),
        (.newerVersion, "config_invalid"),
        (.readFailed(URL(filePath: "/home/user/.config/eminor/config.json")), "io_error"),
        (.writeFailed(URL(filePath: "/home/user/.config/eminor/config.json")), "io_error"),
    ])
    func mapsToStableCode(error: ConfigError, code: String) {
        #expect(error.code == code)
    }
}
