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
            "https://example.com/a?b=c#d", "mailto:me@example.com", "HTTPS://example.com", "tel:+123",
            "  https://example.com  ",
        ])
        func schemeDestinationsAreExternal(_ destination: String) throws {
            let trimmed = destination.trimmingCharacters(in: .whitespaces)
            let url = try #require(URL(string: trimmed))
            #expect(LinkTarget.resolve(destination: destination, from: nil) == .external(url))
        }

        @Test(arguments: ["file:///etc/hosts", "FILE:///x.md", "#heading", "#", "", "   ", "\n"])
        func fileAnchorAndEmptyDestinationsAreIgnored(_ destination: String) {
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
        ])
        private func pathDestinationsResolveAgainstTheNoteFolder(_ testCase: Case) throws {
            let expected = try NotePath(#require(testCase.expected))
            #expect(try Self.resolve(testCase) == .note(expected))
        }

        @Test(arguments: [
            Case("a%2Fb.md", nil),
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
