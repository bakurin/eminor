import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ControlCommandTests {
    @Test(arguments: [
        (#"{"v":1,"cmd":"ping"}"#, ControlCommand.ping),
        (#"{"v":1,"cmd":"panel.show"}"#, .panelShow),
        (#"{"v":1,"cmd":"panel.hide","args":{}}"#, .panelHide),
        (#"{"v":1,"cmd":"panel.toggle"}"#, .panelToggle),
        (#"{"v": 1, "cmd": "note.open", "args": {"ref": "2c1d4a77"}}"#, .noteOpen(ref: "2c1d4a77")),
    ])
    func parsesEachCommand(request: String, expected: ControlCommand) throws {
        #expect(try ControlCommand.parse(Data(request.utf8)) == expected)
    }

    @Test(arguments: [
        #"{"v":1,"cmd":"ping","extra":true}"#,
        #"{"v":1,"cmd":"ping","args":{"x":1}}"#,
    ])
    func ignoresUnknownFieldsForPing(request: String) throws {
        #expect(try ControlCommand.parse(Data(request.utf8)) == .ping)
    }

    @Test func ignoresUnknownFieldsInNoteOpenArgs() throws {
        let request = #"{"v":1,"cmd":"note.open","other":[],"args":{"ref":"a","focus":true}}"#
        #expect(try ControlCommand.parse(Data(request.utf8)) == .noteOpen(ref: "a"))
    }

    @Test(arguments: [
        (#"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":"markdown"}}"#, NoteOpenMode?.some(.markdown)),
        (#"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":"visual"}}"#, .some(.visual)),
        (#"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":"edit"}}"#, .some(.markdown)),
        (#"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":"preview"}}"#, .some(.visual)),
        (#"{"v":1,"cmd":"note.open","args":{"ref":"a"}}"#, nil),
    ])
    func parsesNoteOpenMode(request: String, mode: NoteOpenMode?) throws {
        #expect(try ControlCommand.parse(Data(request.utf8)) == .noteOpen(ref: "a", mode: mode))
    }

    @Test(arguments: [
        #"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":"Edit"}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":""}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":true}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":"a","mode":null}}"#,
    ])
    func rejectsInvalidNoteOpenMode(request: String) {
        let error = #expect(throws: ControlError.self) { try ControlCommand.parse(Data(request.utf8)) }
        #expect(error?.code == .invalidArgument)
        #expect(error?.message == #"mode must be "visual", "markdown", "preview" or "edit""#)
    }

    @Test func requestLineCarriesModeOnlyWhenSet() throws {
        let with = ControlCommand.noteOpen(ref: "a", mode: .visual).requestLine
        expectSameBytes(
            try #require(String(validating: with, as: UTF8.self)),
            #"{"args":{"mode":"preview","ref":"a"},"cmd":"note.open","v":1}"# + "\n"
        )
        #expect(try ControlCommand.parse(with) == .noteOpen(ref: "a", mode: .visual))
        let markdown = ControlCommand.noteOpen(ref: "a", mode: .markdown).requestLine
        expectSameBytes(
            try #require(String(validating: markdown, as: UTF8.self)),
            #"{"args":{"mode":"edit","ref":"a"},"cmd":"note.open","v":1}"# + "\n"
        )
        #expect(try ControlCommand.parse(markdown) == .noteOpen(ref: "a", mode: .markdown))
        let without = try #require(String(validating: ControlCommand.noteOpen(ref: "a").requestLine, as: UTF8.self))
        #expect(!without.contains("mode"))
    }

    @Test func requestLineParsesBackToTheSameCommand() throws {
        let commands: [ControlCommand] = [.ping, .panelShow, .panelHide, .panelToggle, .noteOpen(ref: "a/b é")]
        for command in commands {
            let line = command.requestLine
            #expect(line.last == UInt8(ascii: "\n"))
            #expect(try ControlCommand.parse(line) == command)
        }
    }

    @Test func requestLineIsSortedSingleLineJSON() throws {
        let line = try #require(String(validating: ControlCommand.noteOpen(ref: "a/b").requestLine, as: UTF8.self))
        expectSameBytes(line, #"{"args":{"ref":"a/b"},"cmd":"note.open","v":1}"# + "\n")
    }

    @Test(arguments: [
        "not json",
        "",
        "[]",
        "42",
        "\"ping\"",
        "{}",
        #"{"cmd":"ping"}"#,
        #"{"v":1}"#,
        #"{"v":"1","cmd":"ping"}"#,
        #"{"v":1.5,"cmd":"ping"}"#,
        #"{"v":true,"cmd":"ping"}"#,
        #"{"v":1,"cmd":5}"#,
        #"{"v":1,"cmd":null}"#,
        #"{"v":0,"cmd":"ping"}"#,
        #"{"v":-1,"cmd":"ping"}"#,
    ])
    func malformedRequestIsBadRequest(request: String) {
        expectError(Data(request.utf8), .badRequest)
    }

    @Test func invalidUTF8IsBadRequest() {
        var request = Data(#"{"v":1,"cmd":"ping","x":""#.utf8)
        request.append(0xFF)
        request.append(contentsOf: Array(#""}"#.utf8))
        expectError(request, .badRequest)
    }

    @Test func higherVersionIsUnsupportedVersion() {
        expectError(Data(#"{"v":2,"cmd":"ping"}"#.utf8), .unsupportedVersion)
    }

    @Test func versionIsCheckedBeforeTheCommand() {
        expectError(Data(#"{"v":2,"cmd":"nope"}"#.utf8), .unsupportedVersion)
    }

    @Test(arguments: [#"{"v":1,"cmd":"nope"}"#, #"{"v":1,"cmd":""}"#, #"{"v":1,"cmd":"nope","args":5}"#])
    func unknownCommandIsReported(request: String) {
        expectError(Data(request.utf8), .unknownCommand)
    }

    @Test(arguments: [
        #"{"v":1,"cmd":"ping","args":5}"#,
        #"{"v":1,"cmd":"ping","args":[]}"#,
        #"{"v":1,"cmd":"ping","args":null}"#,
        #"{"v":1,"cmd":"note.open"}"#,
        #"{"v":1,"cmd":"note.open","args":{}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":5}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":null}}"#,
        #"{"v":1,"cmd":"note.open","args":{"ref":""}}"#,
    ])
    func invalidArgumentsAreReported(request: String) {
        expectError(Data(request.utf8), .invalidArgument)
    }

    private func expectError(
        _ request: Data,
        _ code: ControlError.Code,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        do {
            let command = try ControlCommand.parse(request)
            Issue.record("parsed \(command)", sourceLocation: sourceLocation)
        } catch {
            #expect(error.code == code, sourceLocation: sourceLocation)
            #expect(!error.message.isEmpty, sourceLocation: sourceLocation)
        }
    }
}
