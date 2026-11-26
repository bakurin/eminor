import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ControlResponseTests {
    @Test(arguments: [
        #"{"ok": true, "result": {"id": "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77", "path": "work/meeting-notes.md"}}"#,
        #"{"ok": false, "error": {"code": "not_found", "message": "no note matches 2c1d4a77"}}"#,
    ])
    func specExamplesRoundTrip(example: String) throws {
        let response = try #require(ControlResponse.parse(Data(example.utf8)))
        let reparsed = try #require(ControlResponse.parse(response.line))
        #expect(reparsed == response)
        let expected = try JSONDecoder().decode(JSONValue.self, from: Data(example.utf8))
        #expect(try JSONDecoder().decode(JSONValue.self, from: response.line) == expected)
    }

    @Test func parsesSuccessAndFailure() throws {
        #expect(
            ControlResponse.parse(Data(#"{"ok":true,"result":{"visible":true}}"#.utf8))
                == .success(.object(["visible": .bool(true)]))
        )
        #expect(
            ControlResponse.parse(Data(#"{"ok":false,"error":{"code":"ambiguous","message":"m"}}"#.utf8))
                == .failure(ControlError(code: .ambiguous, message: "m"))
        )
    }

    @Test func unknownFieldsInReplyAreIgnored() {
        #expect(
            ControlResponse.parse(Data(#"{"ok":true,"extra":1,"result":{"visible":false}}"#.utf8))
                == .success(.object(["visible": .bool(false)]))
        )
        #expect(
            ControlResponse.parse(
                Data(#"{"ok":false,"extra":[],"error":{"code":"internal","message":"m","hint":1}}"#.utf8)
            )
                == .failure(ControlError(code: .internal, message: "m"))
        )
    }

    @Test func nullIDIsWrittenExplicitly() throws {
        let result = ControlResult.noteOpened(id: nil, path: try NotePath("a.md"))
        let text = try #require(String(validating: ControlResponse.success(result.json).line, as: UTF8.self))
        expectSameBytes(text, #"{"ok":true,"result":{"id":null,"path":"a.md"}}"# + "\n")
    }

    @Test func lineIsSortedWithUnescapedSlashes() throws {
        let result = ControlResult.noteOpened(id: nil, path: try NotePath("work/meeting-notes.md"))
        let text = try #require(String(validating: ControlResponse.success(result.json).line, as: UTF8.self))
        expectSameBytes(text, #"{"ok":true,"result":{"id":null,"path":"work/meeting-notes.md"}}"# + "\n")
    }

    @Test func failureLineIsSortedSingleLine() throws {
        let line = ControlResponse.failure(ControlError(code: .badRequest, message: "a/b")).line
        let text = try #require(String(validating: line, as: UTF8.self))
        expectSameBytes(text, #"{"error":{"code":"bad_request","message":"a/b"},"ok":false}"# + "\n")
    }

    @Test func unknownErrorCodeSurvivesParsing() throws {
        let response = ControlResponse.parse(Data(#"{"ok":false,"error":{"code":"quota","message":"m"}}"#.utf8))
        #expect(response == .failure(ControlError(code: .unknown("quota"), message: "m")))
        let text = try #require(response.flatMap { String(validating: $0.line, as: UTF8.self) })
        expectSameBytes(text, #"{"error":{"code":"quota","message":"m"},"ok":false}"# + "\n")
    }

    @Test(arguments: [
        #"{"ok":true,"result":{}}"#,
        #"{"result":{}}"#,
        #"{"error":{"code":"x","message":"m"}}"#,
        #"{"ok":true}"#,
        #"{"ok":"yes","result":{}}"#,
        #"{"ok":false}"#,
        #"{"ok":false,"error":{"code":"x"}}"#,
        #"{"ok":false,"error":{"code":1,"message":"m"}}"#,
        #"{"ok":false,"error":"x"}"#,
        "[]",
        "not json",
        "",
    ])
    func replyThatBreaksTheProtocolParsesAsNilOrSuccess(reply: String) {
        let parsed = ControlResponse.parse(Data(reply.utf8))
        if reply == #"{"ok":true,"result":{}}"# {
            #expect(parsed == .success(.object([:])))
        } else {
            #expect(parsed == nil)
        }
    }

    @Test func everyKnownCodeRoundTripsThroughItsRawValue() {
        let codes: [ControlError.Code] = [
            .badRequest, .unsupportedVersion, .unknownCommand, .invalidArgument, .notFound, .ambiguous, .internal,
        ]
        for code in codes {
            #expect(ControlError.Code(rawValue: code.rawValue) == code)
        }
    }
}
