import EMinorTestSupport
import Foundation
import Testing

struct CommandTree {
    var options: [String: Set<String>]

    var paths: [String] { options.keys.sorted() }

    // The longest known command path that the words start with
    func path(startingWith words: [String]) -> String? {
        for length in stride(from: words.count, through: 1, by: -1) {
            let candidate = words.prefix(length).joined(separator: " ")
            if options[candidate] != nil {
                return candidate
            }
        }
        return nil
    }

    static func load() async throws -> CommandTree {
        try await withTemporaryRoot { root in
            let harness = CLITestHarness(root: root)
            let result = await harness.run("--experimental-dump-help")
            try #require(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            let command = try #require(object["command"] as? [String: Any])
            var options: [String: Set<String>] = [:]
            collect(command, path: [], into: &options)
            return CommandTree(options: options)
        }
    }

    // Groups are kept as paths too, so a mention of `eminor note` alone is a known path
    private static func collect(_ command: [String: Any], path: [String], into options: inout [String: Set<String>]) {
        let arguments = command["arguments"] as? [[String: Any]] ?? []
        var names: Set<String> = []
        for argument in arguments where argument["shouldDisplay"] as? Bool ?? true {
            for name in argument["names"] as? [[String: Any]] ?? [] where name["kind"] as? String == "long" {
                if let text = name["name"] as? String {
                    names.insert("--" + text)
                }
            }
        }
        if !path.isEmpty {
            options[path.joined(separator: " ")] = names
        }
        for subcommand in command["subcommands"] as? [[String: Any]] ?? [] {
            if let name = subcommand["commandName"] as? String, name != "help" {
                collect(subcommand, path: path + [name], into: &options)
            }
        }
    }
}

enum AgentSkillFiles {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Skills", isDirectory: true)
        .appendingPathComponent("eminor", isDirectory: true)

    static func read(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    static func lines(of text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    static func longOptions(in text: String) -> Set<String> {
        Set(text.matches(of: /--[a-z][a-z-]*/).map { String($0.output) })
    }

    // Maps each `### eminor <path>` heading to the text under it, up to the next heading
    static func commandSections(of reference: String) -> [String: String] {
        var sections: [String: String] = [:]
        var current: String?
        for line in lines(of: reference) {
            if line.hasPrefix("#") {
                if let match = line.wholeMatch(of: /### eminor ([a-z -]+)/) {
                    current = String(match.1)
                    sections[String(match.1), default: ""] = ""
                } else {
                    current = nil
                }
            } else if let current {
                sections[current, default: ""] += line + "\n"
            }
        }
        return sections
    }

    // The title and the frontmatter description name the tool in prose, so they are skipped
    // Every `eminor <path>` on a line with the `--long` options written after it up to the next `eminor` on that line
    static func commandMentions(in text: String) -> [(line: String, words: [String], options: Set<String>)] {
        var mentions: [(String, [String], Set<String>)] = []
        for line in lines(of: text) where !line.hasPrefix("# ") && !line.hasPrefix("description:") {
            let parts = line.split(separator: "eminor ", omittingEmptySubsequences: false)
            for part in parts.dropFirst() {
                let words = part.prefix { $0 != "`" }
                    .split(separator: " ")
                    .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "`)*.,:;")) }
                    .prefix { $0.wholeMatch(of: /[a-z][a-z-]*/) != nil }
                mentions.append((line, Array(words), longOptions(in: String(part))))
            }
        }
        return mentions
    }
}

struct AgentSkillReferenceTests {
    @Test func commandTreeFindsKnownPathsAndOptions() async throws {
        let tree = try await CommandTree.load()

        for path in ["note", "note list", "note open", "search", "folder list", "doctor", "config set", "panel toggle"]
        {
            #expect(tree.options[path] != nil, "missing path \(path)")
        }
        #expect(tree.options["note list"]?.isSuperset(of: ["--folder", "--tag", "--limit", "--dir", "--json"]) == true)
        #expect(tree.options["doctor"]?.contains("--fix") == true)
        #expect(tree.options["note open"]?.isSuperset(of: ["--visual", "--markdown", "--socket"]) == true)
    }

    @Test func everyCommandHasASectionWithItsOptions() async throws {
        let tree = try await CommandTree.load()
        let reference = try AgentSkillFiles.read("reference.md")
        let sections = AgentSkillFiles.commandSections(of: reference)
        let commonOptions = AgentSkillFiles.longOptions(
            in: reference.components(separatedBy: "## Refs").first ?? ""
        )

        let leaves = tree.paths.filter { path in !tree.paths.contains { $0.hasPrefix(path + " ") } }
        for path in leaves {
            let section = try #require(sections[path], "no section for eminor \(path)")
            let written = AgentSkillFiles.longOptions(in: section)
            let known = try #require(tree.options[path])
            let missing = known.subtracting(["--help", "--version"]).subtracting(written).subtracting(commonOptions)
            #expect(missing.isEmpty, "eminor \(path) section lacks \(missing.sorted())")
            let unknown = written.subtracting(known)
            #expect(unknown.isEmpty, "eminor \(path) section lists unknown options \(unknown.sorted())")
        }
        for path in sections.keys {
            #expect(leaves.contains(path), "section for unknown command eminor \(path)")
        }
    }

    @Test(arguments: ["reference.md", "SKILL.md"])
    func mentionedCommandsAndOptionsExist(file: String) async throws {
        let tree = try await CommandTree.load()
        let text = try AgentSkillFiles.read(file)

        let mentions = AgentSkillFiles.commandMentions(in: text)
        #expect(!mentions.isEmpty)
        for mention in mentions {
            guard let path = tree.path(startingWith: mention.words) else {
                Issue.record("unknown command in \(file): \(mention.line)")
                continue
            }
            let known = try #require(tree.options[path])
            let unknown = mention.options.subtracting(known)
            #expect(unknown.isEmpty, "\(file): eminor \(path) has no \(unknown.sorted()) in: \(mention.line)")
        }
    }
}
