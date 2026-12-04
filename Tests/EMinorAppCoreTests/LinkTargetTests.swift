#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct LinkTargetTests {
        private struct Case: Sendable {
            let destination: String
            let notePath: String?
            let expected: String?

            init(_ destination: String, from notePath: String? = nil, _ expected: String?) {
                self.destination = destination
                self.notePath = notePath
                self.expected = expected
            }
        }

        private static func resolve(_ testCase: Case) throws -> LinkTarget {
            let notePath = try testCase.notePath.map { try NotePath($0) }
            return LinkTarget.resolve(destination: testCase.destination, from: notePath)
        }

        @Test(arguments: [
            "https://example.com/a?b=c#d", "mailto:me@example.com", "HTTPS://example.com", "Http://example.com",
            "MAILTO:me@example.com", "  https://example.com  ", "http://example.com/%zz",
        ])
        func allowlistedSchemesAreExternal(_ destination: String) throws {
            let trimmed = destination.trimmingCharacters(in: .whitespaces)
            let url = try #require(URL(string: trimmed))
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .external(url))
        }

        @Test(arguments: ["https://x.y/é?q=ü", "http://www.x.y", "mailto:me@example.com"])
        func bareLinkDestinationsAreExternal(_ destination: String) throws {
            let url = try #require(URL(string: destination))
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .external(url))
        }

        @Test(arguments: [
            "file:///etc/hosts", "FILE:///x.md", "smb://host/share", "afp://host/share", "vnc://host", "ssh://host",
            "applescript://com.apple.scripteditor", "x-apple.systempreferences:com.apple.preference.security",
            "javascript:alert(1)", "tel:+123", "facetime:me@example.com", "sms:+123", "data:text/html,x",
            "custom-app://open", "a+b.c-d://x", "http://[bad",
        ])
        func otherSchemesAreIgnored(_ destination: String) {
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .ignored)
        }

        @Test(arguments: ["#heading", "#", "", "   ", "\n"])
        func anchorAndEmptyDestinationsAreIgnored(_ destination: String) {
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .ignored)
        }

        // A prefix of two or more scheme characters before a colon is a scheme, so such a note name is not
        // reachable by a link; a single letter is a drive letter
        @Test(arguments: ["meeting: notes.md", "note:2.md", "x1:y.md", "Re: plan.md", "ab:c.md"])
        func pathsWithASchemeLikePrefixAreIgnored(_ destination: String) {
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .ignored)
        }

        @Test(arguments: [
            Case("C:/x.md", "C:/x.md"),
            Case("other.md", "other.md"),
            Case("./other.md", "other.md"),
            Case("sub/other.md", "sub/other.md"),
            Case("../other.md", from: "a/b.md", "other.md"),
            Case("../other.md", from: "a/b/c.md", "a/other.md"),
            Case("other.md", from: "a/b.md", "a/other.md"),
            Case("/root.md", from: "a/b.md", "root.md"),
            Case("my%20note.md", "my note.md"),
            Case("other.md#section", "other.md"),
            Case("other.md?x=1", "other.md"),
            Case("Other.MD", "Other.MD"),
            Case("other.md", from: nil, "other.md"),
            Case("a//b/./c.md", "a/b/c.md"),
            Case("../x.md", from: "a/b.md", "x.md"),
            Case("a:b.md", "a:b.md"),
            Case("%zz.md", "%zz.md"),
            Case("a%.md", "a%.md"),
            Case("caf\u{E9}/\u{65E5}\u{672C}.md", "caf\u{E9}/\u{65E5}\u{672C}.md"),
            Case("caf%C3%A9.md", "caf\u{E9}.md"),
            Case("a\nb.md", "a\nb.md"),
            Case("sub/../other.md", from: "x/y.md", "x/other.md"),
        ])
        private func pathDestinationsResolveAgainstTheNoteFolder(_ testCase: Case) throws {
            let expected = try NotePath(#require(testCase.expected))
            #expect(try Self.resolve(testCase) == .note(expected))
        }

        @Test(arguments: [
            Case("a%2Fb.md", nil),
            Case("a%2fb.md", nil),
            Case("../../outside.md", nil),
            Case("../outside.md", nil),
            Case("image.png", nil),
            Case("folder/", nil),
            Case(".hidden/x.md", nil),
            Case("sub/.hidden.md", nil),
            Case("..", from: "a/b.md", nil),
            Case("x.md%00", nil),
            Case("/", nil),
        ])
        private func invalidPathDestinationsAreIgnored(_ testCase: Case) throws {
            #expect(try Self.resolve(testCase) == .ignored)
        }
    }
#endif
