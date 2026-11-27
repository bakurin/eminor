#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Testing

    @testable import EMinorAppCore

    struct TagListInputTests {
        private func names(_ result: Result<[EMinorCore.Tag], TagListInput.InvalidTags>) -> [String]? {
            guard case .success(let tags) = result else {
                return nil
            }
            return tags.map(\.name)
        }

        @Test(
            arguments: [
                ("work home", ["work", "home"]),
                ("work\thome", ["work", "home"]),
                ("  work   home\n", ["work", "home"]),
                ("#work #home", ["work", "home"]),
                ("work #home", ["work", "home"]),
                ("work/clients a-b_c", ["work/clients", "a-b_c"]),
                ("work Work work", ["work", "Work", "work"]),
                ("", []),
                (" \t ", []),
            ])
        func parsesValidTags(text: String, expected: [String]) {
            #expect(names(TagListInput.parse(text)) == expected)
        }

        @Test(
            arguments: [
                ("a.b", ["a.b"]),
                ("#", ["#"]),
                ("work 🎉 ok #", ["🎉", "#"]),
                ("a.b #c d.e", ["a.b", "d.e"]),
            ])
        func namesEveryInvalidWordInOrder(text: String, expected: [String]) {
            guard case .failure(let invalid) = TagListInput.parse(text) else {
                Issue.record("expected failure for \(text)")
                return
            }
            #expect(invalid.names == expected)
        }

        @Test func textJoinsTagsAsWrittenWithSingleSpaces() throws {
            let tags = try ["Work", "a/b", "x-y"].map { try EMinorCore.Tag($0) }
            expectSameBytes(TagListInput.text(for: tags), "Work a/b x-y")
        }

        @Test func textOfNoTagsIsEmpty() {
            expectSameBytes(TagListInput.text(for: []), "")
        }

        @Test func textRoundTripKeepsDecomposedSpelling() throws {
            let decomposed = "cafe\u{301}"
            let tags = try [EMinorCore.Tag(decomposed), EMinorCore.Tag("#work")]
            let text = TagListInput.text(for: tags)
            expectSameBytes(text, "\(decomposed) work")
            guard case .success(let parsed) = TagListInput.parse(text) else {
                Issue.record("expected success")
                return
            }
            #expect(parsed.count == 2)
            expectSameBytes(parsed[0].name, decomposed)
            expectSameBytes(parsed[1].name, "work")
        }
    }
#endif
