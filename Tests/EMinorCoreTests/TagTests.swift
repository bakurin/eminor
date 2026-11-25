import EMinorTestSupport
import Testing

@testable import EMinorCore

struct TagTests {
    @Test(arguments: [
        ("work", "work"),
        ("#work", "work"),
        ("Work", "Work"),
        ("work/clients", "work/clients"),
        ("#work/clients/acme", "work/clients/acme"),
        ("to_do", "to_do"),
        ("follow-up", "follow-up"),
        ("2026", "2026"),
        ("cafe\u{301}", "cafe\u{301}"),
        ("caf\u{E9}", "caf\u{E9}"),
        ("\u{939}\u{93F}\u{902}\u{926}\u{940}", "\u{939}\u{93F}\u{902}\u{926}\u{940}"),
    ])
    func validTagsKeepNameAsWritten(raw: String, expected: String) throws {
        let tag = try Tag(raw)
        expectSameBytes(tag.name, expected)
    }

    @Test(arguments: [
        ("", TagError.empty),
        ("#", .empty),
        ("two words", .invalidCharacter(" ")),
        ("work ", .invalidCharacter(" ")),
        ("tab\there", .invalidCharacter("\t")),
        ("work.notes", .invalidCharacter(".")),
        ("work,meeting", .invalidCharacter(",")),
        ("##work", .invalidCharacter("#")),
        ("ok\u{1F44D}", .invalidCharacter("\u{1F44D}")),
        ("1\u{FE0F}\u{20E3}", .invalidCharacter("1\u{FE0F}\u{20E3}")),
        ("a\u{200D}b", .invalidCharacter("a\u{200D}")),
    ])
    func invalidTagsThrow(raw: String, error: TagError) {
        #expect(throws: error) {
            try Tag(raw)
        }
    }

    @Test func comparisonIgnoresCase() throws {
        let upper = try Tag("Work")
        let lower = try Tag("work")
        #expect(upper == lower)
        #expect(upper.hashValue == lower.hashValue)
        #expect(Set([upper, lower]).count == 1)
        expectSameBytes(upper.name, "Work")
        expectSameBytes(lower.name, "work")
    }

    @Test func canonicallyEquivalentSpellingsAreTheSameTag() throws {
        let decomposed = try Tag("cafe\u{301}")
        let composed = try Tag("caf\u{E9}")
        #expect(decomposed == composed)
        #expect(decomposed.hashValue == composed.hashValue)
        expectSameBytes(decomposed.name, "cafe\u{301}")
    }

    @Test func leadingHashDoesNotAffectIdentity() throws {
        #expect(try Tag("#work") == Tag("work"))
    }

    @Test(arguments: [
        ("\u{130}stanbul", "istanbul"),
        ("Stra\u{DF}e", "STRASSE"),
    ])
    func lowercasingIsNotFullCaseFolding(first: String, second: String) throws {
        #expect(try Tag(first) != Tag(second))
    }
    @Test(arguments: [
        ("work", "work"),
        ("work", "WORK"),
        ("Work", "work"),
        ("caf\u{E9}", "cafe\u{301}"),
        ("cafe\u{301}", "CAF\u{C9}"),
        ("work", "work/clients"),
        ("work", "Work/Clients/acme"),
        ("work/clients", "work/clients/acme"),
        ("caf\u{E9}", "cafe\u{301}/x"),
    ])
    func includesItselfAndNestedTags(tag: String, other: String) throws {
        #expect(try EMinorCore.Tag(tag).includes(EMinorCore.Tag(other)))
    }

    @Test(arguments: [
        ("work/clients", "work"),
        ("work/clients/acme", "work"),
        ("work", "workshop"),
        ("work", "work-life"),
        ("work", "work_life"),
        ("work/clients", "work/client"),
        ("cafe", "caf\u{E9}/x"),
        ("work", "home/work"),
    ])
    func doesNotIncludeParentsOrOtherTags(tag: String, other: String) throws {
        #expect(try !EMinorCore.Tag(tag).includes(EMinorCore.Tag(other)))
    }
}
