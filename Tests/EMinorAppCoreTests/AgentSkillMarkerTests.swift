#if os(macOS)
    import EMinorTestSupport
    import Testing

    @testable import EMinorAppCore

    struct AgentSkillMarkerTests {
        @Test(arguments: [
            ("a\nb\n", "a\nb\n<!-- eminor-skill 1.2 -->\n"),
            ("a\nb", "a\nb\n<!-- eminor-skill 1.2 -->\n"),
            ("a\r\nb\r\n", "a\r\nb\r\n<!-- eminor-skill 1.2 -->\n"),
            ("a\r\nb", "a\r\nb\n<!-- eminor-skill 1.2 -->\n"),
        ])
        func markedAppendsTheMarkerLine(skill: String, expected: String) {
            expectSameBytes(AgentSkillMarker.marked(skill, version: "1.2"), expected)
        }

        @Test(arguments: [
            "a\nb\n",
            "a\nb",
            "a\r\nb\r\n",
            "a\r\nb",
        ])
        func markedTextIsMarked(skill: String) {
            #expect(AgentSkillMarker.isMarked(AgentSkillMarker.marked(skill, version: "1.2")))
        }

        @Test(arguments: [
            ("a\n<!-- eminor-skill 1.2 -->", true),
            ("a\n<!-- eminor-skill 1.2 -->\n\n  \n", true),
            ("<!-- eminor-skill 1.2 -->", true),
            ("a\nb\n", false),
            ("", false),
            ("<!-- eminor-skill 1.2 -->\nmore text\n", false),
            ("a <!-- eminor-skill 1.2 -->\n", false),
            ("a\r\n<!-- eminor-skill 1.2 -->\r\n", true),
        ])
        func isMarkedLooksAtTheLastLineOnly(skill: String, expected: Bool) {
            #expect(AgentSkillMarker.isMarked(skill) == expected)
        }
    }
#endif
