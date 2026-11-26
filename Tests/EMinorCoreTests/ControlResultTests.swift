import Foundation
import Testing

@testable import EMinorCore

struct ControlResultTests {
    @Test func pingCarriesAppVersionAndProtocol() {
        #expect(ControlResult.ping(app: "1.0.0").json == .object(["app": .string("1.0.0"), "protocol": .integer(1)]))
    }

    @Test(arguments: [true, false])
    func panelCarriesVisibility(isVisible: Bool) {
        #expect(ControlResult.panel(isVisible: isVisible).json == .object(["visible": .bool(isVisible)]))
    }

    @Test func noteOpenedCarriesIDAndPath() throws {
        let id = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"))
        let path = try NotePath("work/meeting-notes.md")
        #expect(
            ControlResult.noteOpened(id: id, path: path).json
                == .object([
                    "id": .string("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"),
                    "path": .string("work/meeting-notes.md"),
                ])
        )
    }

    @Test func noteWithoutIDHasNullID() throws {
        let path = try NotePath("a.md")
        #expect(ControlResult.noteOpened(id: nil, path: path).json == .object(["id": .null, "path": .string("a.md")]))
    }
}
