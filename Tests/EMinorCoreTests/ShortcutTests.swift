import EMinorTestSupport
import Testing

@testable import EMinorCore

struct ShortcutTests {
    struct Parsed: Sendable {
        let modifiers: Set<Shortcut.Modifier>
        let key: Shortcut.Key
    }

    @Test(arguments: [
        ("ctrl+opt+n", "ctrl+opt+n"),
        ("cmd+shift+space", "shift+cmd+space"),
        ("control+option+n", "ctrl+opt+n"),
        ("alt+command+k", "opt+cmd+k"),
        ("CTRL+OPT+N", "ctrl+opt+n"),
        ("Cmd+Shift+Space", "shift+cmd+space"),
        ("cmd+shift+opt+ctrl+a", "ctrl+opt+shift+cmd+a"),
        ("opt+ctrl+z", "ctrl+opt+z"),
        ("ctrl+space", "ctrl+space"),
        ("ctrl+return", "ctrl+return"),
        ("ctrl+tab", "ctrl+tab"),
        ("ctrl+escape", "ctrl+escape"),
        ("ctrl+up", "ctrl+up"),
        ("ctrl+down", "ctrl+down"),
        ("ctrl+left", "ctrl+left"),
        ("ctrl+right", "ctrl+right"),
        ("cmd+f1", "cmd+f1"),
        ("cmd+F20", "cmd+f20"),
        ("opt+f9", "opt+f9"),
        ("ctrl+0", "ctrl+0"),
        ("ctrl+9", "ctrl+9"),
        ("ctrl+f", "ctrl+f"),
        ("CONTROL+ALT+RETURN", "ctrl+opt+return"),
    ])
    func validInputParsesToCanonicalForm(input: String, canonical: String) throws {
        let shortcut = try #require(Shortcut(parsing: input))
        expectSameBytes(shortcut.description, canonical)
    }

    @Test(arguments: ["ctrl+opt+n", "shift+cmd+space", "ctrl+opt+shift+cmd+f20", "opt+7"])
    func canonicalFormParsesBackToTheSameShortcut(canonical: String) throws {
        let shortcut = try #require(Shortcut(parsing: canonical))
        #expect(Shortcut(parsing: shortcut.description) == shortcut)
    }

    @Test(arguments: [
        ("cmd+shift+space", Parsed(modifiers: [.command, .shift], key: .space)),
        ("ctrl+opt+n", Parsed(modifiers: [.control, .option], key: .letter("n"))),
        ("ALT+Q", Parsed(modifiers: [.option], key: .letter("q"))),
        ("cmd+5", Parsed(modifiers: [.command], key: .digit("5"))),
        ("ctrl+f12", Parsed(modifiers: [.control], key: .function(12))),
    ])
    func parsesModifiersAndKey(input: String, expected: Parsed) throws {
        let shortcut = try #require(Shortcut(parsing: input))
        #expect(shortcut.modifiers == expected.modifiers)
        #expect(shortcut.key == expected.key)
    }

    @Test func aliasesAndCaseProduceEqualShortcuts() throws {
        let aliased = try #require(Shortcut(parsing: "control+option+N"))
        let canonical = try #require(Shortcut(parsing: "opt+ctrl+n"))
        #expect(aliased == canonical)
    }

    @Test(arguments: [
        "",
        "n",
        "ctrl",
        "shift+n",
        "ctrl+",
        "ctrl+opt",
        "ctrl+n+opt",
        "ctrl+a+b",
        "ctrl++n",
        "+ctrl+n",
        "ctrl+ctrl+n",
        "opt+alt+n",
        "cmd+command+n",
        "ctrl+f21",
        "ctrl+f0",
        "ctrl+f01",
        "ctrl+f+1",
        "ctrl+f-1",
        "ctrl+é",
        "ctrl + n",
        " ctrl+n",
        "ctrl+n ",
        "ctrl+\u{212A}",
        "ctrl+\u{FF4E}",
        "ctr\u{131}+n",
        "ctrl+enter",
        "ctrl+esc",
        "ctrl+-",
        "ctrl+10",
        "ctrl+shift",
        "fn+ctrl+n",
    ])
    func invalidInputDoesNotParse(input: String) {
        #expect(Shortcut(parsing: input) == nil)
    }

    @Test func memberwiseInitAgreesWithParsing() {
        #expect(Shortcut(modifiers: [.control, .option], key: .letter("m")) == Shortcut(parsing: "ctrl+opt+m"))
        #expect(Shortcut(modifiers: [.command], key: .function(20)) == Shortcut(parsing: "cmd+f20"))
    }

    @Test(arguments: [
        Shortcut(modifiers: [.shift], key: .letter("a")),
        Shortcut(modifiers: [.control], key: .letter("A")),
        Shortcut(modifiers: [.control], key: .letter("\u{FF4E}")),
        Shortcut(modifiers: [.control], key: .digit("a")),
        Shortcut(modifiers: [.control], key: .function(0)),
        Shortcut(modifiers: [.control], key: .function(21)),
    ])
    func memberwiseInitRejectsInvalidParts(shortcut: Shortcut?) {
        #expect(shortcut == nil)
    }
}
