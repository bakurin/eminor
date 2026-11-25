import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct NoteIDTests {
    private static let sampleDate = Date(timeIntervalSince1970: 1_763_800_000.123_456)

    private static func bytes(of id: NoteID) -> [UInt8] {
        withUnsafeBytes(of: id.uuid.uuid) { Array($0) }
    }

    @Test func v7HasVersionSevenAndRFCVariant() {
        var generator = SeededGenerator(seed: 1)
        for _ in 0..<100 {
            let bytes = Self.bytes(of: NoteID.makeV7(at: Self.sampleDate, using: &generator))
            #expect(bytes[6] >> 4 == 0x7)
            #expect(bytes[8] >> 6 == 0b10)
        }
    }

    @Test(arguments: [0.0, 0.000_9, 1.0, 1_763_800_000.123_456, 1_763_800_000.999_999])
    func v7StartsWithMillisecondTimestamp(seconds: Double) {
        var generator = SeededGenerator(seed: 2)
        let id = NoteID.makeV7(at: Date(timeIntervalSince1970: seconds), using: &generator)
        let timestamp = Self.bytes(of: id).prefix(6).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        #expect(timestamp == UInt64((seconds * 1000).rounded(.down)))
    }

    @Test func v7BeforeEpochUsesZeroTimestamp() {
        var generator = SeededGenerator(seed: 3)
        let id = NoteID.makeV7(at: Date(timeIntervalSince1970: -10), using: &generator)
        #expect(Self.bytes(of: id).prefix(6).allSatisfy { $0 == 0 })
    }

    @Test(arguments: [1e15, .infinity])
    func v7BeyondFortyEightBitsUsesTheMaximumTimestamp(seconds: Double) {
        var generator = SeededGenerator(seed: 4)
        let id = NoteID.makeV7(at: Date(timeIntervalSince1970: seconds), using: &generator)
        #expect(Self.bytes(of: id).prefix(6).allSatisfy { $0 == 0xFF })
    }

    @Test func v7FromOneGeneratorDiffer() {
        var generator = SeededGenerator(seed: 4)
        let ids = (0..<1000).map { _ in NoteID.makeV7(at: Self.sampleDate, using: &generator) }
        #expect(Set(ids).count == ids.count)
    }

    @Test func v7IsDeterministicForSameSeed() {
        var first = SeededGenerator(seed: 5)
        var second = SeededGenerator(seed: 5)
        #expect(NoteID.makeV7(at: Self.sampleDate, using: &first) == NoteID.makeV7(at: Self.sampleDate, using: &second))
    }

    @Test func descriptionIsLowercaseCanonical() {
        var generator = SeededGenerator(seed: 6)
        let id = NoteID.makeV7(at: Self.sampleDate, using: &generator)
        let text = id.description
        expectSameBytes(text, text.lowercased())
        #expect(text.utf8.count == 36)
        #expect(NoteID(text) == id)
        let dashOffsets = text.utf8.enumerated().filter { $0.element == UInt8(ascii: "-") }.map(\.offset)
        #expect(dashOffsets == [8, 13, 18, 23])
    }

    @Test(arguments: [
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
        "0195F3A2-7C1E-7B3D-9F2A-1C2D3E4F5A6B",
        "0195f3a2-7C1E-7b3d-9F2A-1c2d3e4f5a6b",
        "f47ac10b-58cc-4372-a567-0e02b2c3d479",
        "F47AC10B-58CC-4372-A567-0E02B2C3D479",
        "00000000-0000-0000-0000-000000000000",
    ])
    func parsesCanonicalFormOfAnyVersionAndCase(text: String) throws {
        let id = try #require(NoteID(text))
        expectSameBytes(id.description, text.lowercased())
    }

    @Test(arguments: [
        "",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b7",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6g",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6 ",
        " 0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
        "0195f3a27c1e7b3d9f2a1c2d3e4f5a6b",
        "0195f3a2_7c1e_7b3d_9f2a_1c2d3e4f5a6b",
        "0195f3a-27c1e-7b3d-9f2a-1c2d3e4f5a6b",
        "{0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b}",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6\u{E9}",
    ])
    func rejectsNonCanonicalText(text: String) {
        #expect(NoteID(text) == nil)
    }

    @Test func shortIDIsLastEightHexCharacters() throws {
        let id = try #require(NoteID("0195F3A2-7C1E-7B3D-9F2A-1C2D3E4F5A6B"))
        expectSameBytes(id.shortID, "3e4f5a6b")
    }

    @Test(arguments: [
        "5a6b",
        "f5a6b",
        "3e4f5a6b",
        "3E4F5A6B",
        "2d3e4f5a6b",
        "9f2a-1c2d3e4f5a6b",
        "9f2a1c2d3e4f5a6b",
        "-5a6b",
        "5a-6b",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
        "0195f3a27c1e7b3d9f2a1c2d3e4f5a6b",
    ])
    func matchesHexSuffix(suffix: String) throws {
        let id = try #require(NoteID("0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b"))
        #expect(id.matches(suffix: suffix))
    }

    @Test(arguments: [
        "",
        "a6b",
        "6b",
        "5a-b",
        "----",
        "5a6c",
        "0195",
        "0195f3a2",
        "5a6g",
        "5a 6b",
        "x5a6b",
        "10195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
    ])
    func rejectsShortNonHexOrNonMatchingSuffix(suffix: String) throws {
        let id = try #require(NoteID("0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b"))
        #expect(!id.matches(suffix: suffix))
    }

    @Test(arguments: [
        "5a6b",
        "5A6B",
        "4a77",
        "-5a6b",
        "5a-6b",
        "----5a6b",
        "3e4f5a6b",
        "0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
        "10195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b",
    ])
    func hexWithAtLeastFourDigitsIsASuffix(text: String) {
        #expect(NoteID.isSuffix(text))
    }

    @Test(arguments: [
        "",
        "a6b",
        "5a-b",
        "----",
        "5a6g",
        "5a 6b",
        "x5a6b",
        "5a6b.md",
        "work/5a6b",
        "\u{FF15}a6b",
    ])
    func shortOrNonHexTextIsNotASuffix(text: String) {
        #expect(!NoteID.isSuffix(text))
    }

    // Every text here is either a suffix of the id or not suffix-shaped, so the two checks must agree
    @Test(arguments: ["5a6b", "5A6B", "3e4f-5a6b", "4f5a6b", "a6b", "5a-b", "5a6g", "x5a6b", "", "----"])
    func isSuffixAgreesWithMatchesSuffix(text: String) throws {
        let id = try #require(NoteID("0195f3a2-7c1e-7b3d-9f2a-1c2d3e4f5a6b"))
        #expect(NoteID.isSuffix(text) == id.matches(suffix: text))
    }
}
