import EMinorTestSupport
import Testing

@testable import EMinorCore

struct NotePathTests {
    @Test(arguments: [
        ("acme.md", "", "acme.md"),
        ("work/acme.md", "work", "acme.md"),
        ("work/clients/acme.md", "work/clients", "acme.md"),
        ("Acme.MD", "", "Acme.MD"),
        ("work/acme.Md", "work", "acme.Md"),
        ("Meeting notes.md", "", "Meeting notes.md"),
        ("caf\u{E9}/r\u{E9}sum\u{E9}.md", "caf\u{E9}", "r\u{E9}sum\u{E9}.md"),
        ("cafe\u{301}/cafe\u{301}.md", "cafe\u{301}", "cafe\u{301}.md"),
        ("\u{939}\u{93F}\u{902}\u{926}\u{940}.md", "", "\u{939}\u{93F}\u{902}\u{926}\u{940}.md"),
        ("a/\u{301}b.md", "a", "\u{301}b.md"),
        ("work.notes/v1.2.md", "work.notes", "v1.2.md"),
    ])
    func validPathsSplitIntoFolderAndFilename(raw: String, folder: String, filename: String) throws {
        let path = try NotePath(raw)
        expectSameBytes(path.folder, folder)
        expectSameBytes(path.filename, filename)
        expectSameBytes(path.description, raw)
    }

    @Test(arguments: [
        ("", "acme.md", "acme.md"),
        ("work", "acme.md", "work/acme.md"),
        ("work/clients", "Acme.MD", "work/clients/Acme.MD"),
        ("cafe\u{301}", "cafe\u{301}.md", "cafe\u{301}/cafe\u{301}.md"),
    ])
    func folderAndFilenameJoinIntoDescription(folder: String, filename: String, description: String) throws {
        let path = try NotePath(folder: folder, filename: filename)
        expectSameBytes(path.folder, folder)
        expectSameBytes(path.filename, filename)
        expectSameBytes(path.description, description)
        #expect(try NotePath(description) == path)
    }

    @Test(arguments: [
        "",
        "/acme.md",
        "/Users/me/notes/acme.md",
        "work/",
        "work//acme.md",
        "../acme.md",
        "work/../acme.md",
        "./acme.md",
        "work/./acme.md",
        "..",
        ".",
        ".trash/acme.md",
        "work/.trash/acme.md",
        ".hidden.md",
        "work/.hidden.md",
        ".\u{301}hidden.md",
        ".md",
        "acme",
        "acme.txt",
        "acme.md.txt",
        "acme.mdx",
        "work.md/",
        "ac\u{0}me.md",
        "work\u{0}/acme.md",
        "acme.m\u{301}d",
        "acme.md\u{301}",
    ])
    func invalidPathsThrow(raw: String) {
        #expect(throws: StoreError.invalidPath(raw)) {
            try NotePath(raw)
        }
    }

    @Test(arguments: [
        ("/work", "acme.md"),
        ("work/", "acme.md"),
        ("work//clients", "acme.md"),
        ("..", "acme.md"),
        (".trash", "acme.md"),
        ("work/.git", "acme.md"),
        ("work", ""),
        ("work", "acme"),
        ("work", ".acme.md"),
        ("work", "clients/acme.md"),
        ("work", "ac\u{0}me.md"),
    ])
    func invalidFolderOrFilenameThrows(folder: String, filename: String) {
        let joined = folder.isEmpty ? filename : "\(folder)/\(filename)"
        #expect(throws: StoreError.invalidPath(joined)) {
            try NotePath(folder: folder, filename: filename)
        }
    }

    @Test func canonicallyEquivalentSpellingsAreDifferentPaths() throws {
        let composed = try NotePath("caf\u{E9}.md")
        let decomposed = try NotePath("cafe\u{301}.md")
        #expect(composed != decomposed)
        #expect(Set([composed, decomposed]).count == 2)
        #expect((composed < decomposed) != (decomposed < composed))
    }

    @Test func caseVariantsAreDifferentPaths() throws {
        #expect(try NotePath("Acme.md") != NotePath("acme.md"))
    }

    @Test func equalPathsHashEqually() throws {
        let first = try NotePath("work/acme.md")
        let second = try NotePath(folder: "work", filename: "acme.md")
        #expect(first == second)
        #expect(first.hashValue == second.hashValue)
        #expect(!(first < second) && !(second < first))
    }

    @Test func orderingFollowsUTF8Bytes() throws {
        let paths = try ["work/b.md", "caf\u{E9}.md", "Work.md", "cafe\u{301}.md", "work-x/a.md", "work/a.md"]
            .map(NotePath.init(_:))
        let sorted = paths.sorted().map(\.description)
        let expected = ["Work.md", "cafe\u{301}.md", "caf\u{E9}.md", "work-x/a.md", "work/a.md", "work/b.md"]
        #expect(sorted.map { Array($0.utf8) } == expected.map { Array($0.utf8) })
    }

    @Test(arguments: [
        ("acme.md", [String]()),
        ("work/acme.md", ["work"]),
        ("work/clients/acme.md", ["work", "clients"]),
        ("a/\u{301}b/c.md", ["a", "\u{301}b"]),
    ])
    func folderComponentsSplitTheFolder(raw: String, components: [String]) throws {
        let path = try NotePath(raw)
        #expect(path.folderComponents.map { Array($0.utf8) } == components.map { Array($0.utf8) })
    }

    @Test(arguments: [
        ("", [String]()),
        ("work", ["work"]),
        ("work/clients", ["work", "clients"]),
        ("work.notes/v1", ["work.notes", "v1"]),
        ("a/\u{301}b", ["a", "\u{301}b"]),
    ])
    func validatedFolderComponentsSplitAValidFolder(folder: String, components: [String]) throws {
        let result = try NotePath.validatedFolderComponents(folder)
        #expect(result.map { Array($0.utf8) } == components.map { Array($0.utf8) })
    }

    @Test(arguments: [
        ("acme.md", "acme", ".md"),
        ("work/Acme.MD", "Acme", ".MD"),
        ("a.b.Md", "a.b", ".Md"),
        ("cafe\u{301}.md", "cafe\u{301}", ".md"),
        ("x.md.md", "x.md", ".md"),
    ])
    func filenameSplitsIntoStemAndExtension(raw: String, stem: String, fileExtension: String) throws {
        let path = try NotePath(raw)
        expectSameBytes(path.filenameStem, stem)
        expectSameBytes(path.filenameExtension, fileExtension)
    }

    @Test(arguments: ["/", "/work", "work/", "a//b", ".", "..", "work/..", ".trash", "work/.git", "./work", "a\u{0}b"])
    func validatedFolderComponentsRejectAnInvalidFolder(folder: String) {
        #expect(throws: StoreError.invalidPath(folder)) {
            try NotePath.validatedFolderComponents(folder)
        }
    }

    @Test(arguments: [
        ("a", "a.md"),
        ("a.md", "a.md"),
        ("a.MD", "a.MD"),
        ("a.Md", "a.Md"),
        ("work/a", "work/a.md"),
        ("work/a.md", "work/a.md"),
        ("a.txt", "a.txt.md"),
        ("a.mdx", "a.mdx.md"),
        ("4a77", "4a77.md"),
        ("cafe\u{301}", "cafe\u{301}.md"),
    ])
    func optionalExtensionIsAppendedWhenMissing(ref: String, description: String) throws {
        expectSameBytes(try NotePath(withOptionalExtension: ref).description, description)
    }

    @Test(arguments: ["", "../x", "work/../x", "/x", "/Users/me/notes/x.md", "work/", ".hidden", ".md", "a\u{0}b"])
    func invalidRefWithOptionalExtensionThrowsWithTheRefAsTyped(ref: String) {
        #expect(throws: StoreError.invalidPath(ref)) {
            try NotePath(withOptionalExtension: ref)
        }
    }
}
