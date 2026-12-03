import Foundation
import Testing

struct AgentSkillFileTests {
    private func frontmatter(of text: String) throws -> [String] {
        let lines = AgentSkillFiles.lines(of: text)
        try #require(lines.first == "---", "SKILL.md must start with frontmatter")
        let end = try #require(lines.dropFirst().firstIndex(of: "---"), "frontmatter is not closed")
        return Array(lines[1..<end])
    }

    private func value(of key: String, in frontmatter: [String]) -> String? {
        frontmatter.first { $0.hasPrefix(key + ":") }.map {
            String($0.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
        }
    }

    @Test func skillNameMatchesItsFolder() throws {
        let fields = try frontmatter(of: AgentSkillFiles.read("SKILL.md"))

        #expect(value(of: "name", in: fields) == "eminor")
        #expect(AgentSkillFiles.directory.lastPathComponent == "eminor")
    }

    @Test func descriptionIsOneLineWithinTheLimit() throws {
        let fields = try frontmatter(of: AgentSkillFiles.read("SKILL.md"))

        let description = try #require(value(of: "description", in: fields))
        #expect(!description.isEmpty)
        #expect(description.count <= 1024)
        let keyLines = fields.filter { $0.hasPrefix("description:") }
        #expect(keyLines.count == 1)
        for line in fields where line.hasPrefix(" ") || line.hasPrefix("\t") {
            Issue.record("frontmatter continuation line, so a value spans lines: \(line)")
        }
    }

    @Test func sourceHasNoOwnershipMarker() throws {
        let text = try AgentSkillFiles.read("SKILL.md")

        for line in AgentSkillFiles.lines(of: text) {
            #expect(!line.hasPrefix("<!-- eminor-skill"))
        }
    }
}
