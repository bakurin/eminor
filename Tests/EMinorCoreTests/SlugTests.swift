import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct SlugTests {
    // 2026-11-22T13:04:05Z
    private static let createdAt = Date(timeIntervalSince1970: 1_795_352_645)
    private static let plusTwo = TimeZone(secondsFromGMT: 2 * 3600) ?? .gmt

    @Test(arguments: [
        ("Hello World", "hello-world"),
        ("  Hello,   World!  ", "hello-world"),
        ("Cafe\u{301} au lait", "caf\u{E9}-au-lait"),
        ("E\u{301}TE\u{301}", "\u{E9}t\u{E9}"),
        ("q\u{301}uick", "q\u{301}uick"),
        ("\u{939}\u{93F}\u{902}\u{926}\u{940} notes", "\u{939}\u{93F}\u{902}\u{926}\u{940}-notes"),
        ("\u{BD} cup", "\u{BD}-cup"),
        ("Meeting \u{1F44D} notes", "meeting-notes"),
        ("Step 1\u{FE0F}\u{20E3} done", "step-done"),
        ("a\u{200D}b", "b"),
        ("---a---b---", "a-b"),
        ("C++ & Swift", "c-swift"),
        ("2026 plan", "2026-plan"),
        ("snake_case/path", "snake-case-path"),
    ])
    func makeAppliesCharacterRules(title: String, expected: String) {
        expectSameBytes(Slug.make(title: title, createdAt: Self.createdAt, timeZone: Self.plusTwo), expected)
    }

    @Test(arguments: [
        (String(repeating: "a", count: 81), String(repeating: "a", count: 80)),
        (String(repeating: "a", count: 80), String(repeating: "a", count: 80)),
        (String(repeating: "a", count: 79) + " b", String(repeating: "a", count: 79)),
        (String(repeating: "\u{E9}", count: 41), String(repeating: "\u{E9}", count: 40)),
        ("a" + String(repeating: "\u{E9}", count: 40), "a" + String(repeating: "\u{E9}", count: 39)),
        (String(repeating: "\u{915}", count: 27), String(repeating: "\u{915}", count: 26)),
        (String(repeating: "e\u{301}", count: 41), String(repeating: "\u{E9}", count: 40)),
    ])
    func makeTruncatesToEightyBytesOnCharacterBoundary(title: String, expected: String) {
        let slug = Slug.make(title: title, createdAt: Self.createdAt, timeZone: Self.plusTwo)
        expectSameBytes(slug, expected)
        #expect(slug.utf8.count <= 80)
    }

    @Test(arguments: [
        "",
        "   ",
        "!!!",
        "\u{1F44D}",
        "1\u{FE0F}\u{20E3}",
        "a" + String(repeating: "\u{301}", count: 50),
    ])
    func makeFallsBackToLocalCreationTime(title: String) {
        expectSameBytes(Slug.make(title: title, createdAt: Self.createdAt, timeZone: Self.plusTwo), "2026-11-22-150405")
    }

    private static let fallbackCases: [(seconds: Double, offsetSeconds: Int, expected: String)] = [
        (1_795_352_645.999, 7200, "2026-11-22-150405"),
        (1_795_352_645, 0, "2026-11-22-130405"),
        (1_795_352_645, -18000, "2026-11-22-080405"),
        (1_795_390_200, 7200, "2026-11-23-013000"),
        (1_795_314_000, -18000, "2026-11-21-212000"),
    ]

    @Test(arguments: fallbackCases)
    func fallbackUsesGivenTimeZone(seconds: Double, offsetSeconds: Int, expected: String) throws {
        let timeZone = try #require(TimeZone(secondsFromGMT: offsetSeconds))
        let slug = Slug.make(title: "", createdAt: Date(timeIntervalSince1970: seconds), timeZone: timeZone)
        expectSameBytes(slug, expected)
    }

    @Test(arguments: [
        ("con", "con-note"),
        ("CON", "con-note"),
        ("Con!", "con-note"),
        ("prn", "prn-note"),
        ("aux", "aux-note"),
        ("nul", "nul-note"),
        ("com1", "com1-note"),
        ("COM9", "com9-note"),
        ("lpt1", "lpt1-note"),
        ("lpt9", "lpt9-note"),
        ("com10", "com10"),
        ("com0", "com0"),
        ("con.md", "con-md"),
        ("console", "console"),
    ])
    func makeAvoidsReservedNames(title: String, expected: String) {
        expectSameBytes(Slug.make(title: title, createdAt: Self.createdAt, timeZone: Self.plusTwo), expected)
    }

    @Test func candidatesStartWithSlugThenNumberedSuffixes() {
        let candidates = Array(Slug.candidates(for: "note").prefix(4))
        #expect(candidates == ["note", "note-2", "note-3", "note-4"])
    }

    @Test func candidatesAreProducedLazily() {
        var iterator = Slug.candidates(for: "x").makeIterator()
        var produced: [String] = []
        for _ in 0..<1000 {
            guard let candidate = iterator.next() else {
                break
            }
            produced.append(candidate)
        }
        #expect(produced.count == 1000)
        #expect(produced.last == "x-1000")
    }

    @Test func candidatesKeepSlugBytes() {
        let first = Array(Slug.candidates(for: "caf\u{E9}").prefix(2))
        #expect(first.count == 2)
        expectSameBytes(first[0], "caf\u{E9}")
        expectSameBytes(first[1], "caf\u{E9}-2")
    }

    @Test(arguments: [
        ["caf\u{E9}.md", "cafe\u{301}.md", "CAF\u{C9}.md", "CAFE\u{301}.md", "Caf\u{E9}.MD"],
        ["note.md", "Note.md", "NOTE.MD"],
    ])
    func collisionKeyMatchesNormalisationAndCaseVariants(variants: [String]) throws {
        let first = try #require(variants.first)
        let expected = Slug.collisionKey(first)
        for variant in variants {
            expectSameBytes(Slug.collisionKey(variant), expected)
        }
    }

    @Test func collisionKeyIsNormalisedLowercase() {
        expectSameBytes(Slug.collisionKey("CAFE\u{301}.md"), "caf\u{E9}.md")
    }

    @Test func collisionKeyDistinguishesDifferentNames() {
        #expect(Array(Slug.collisionKey("note.md").utf8) != Array(Slug.collisionKey("note-2.md").utf8))
    }
}
