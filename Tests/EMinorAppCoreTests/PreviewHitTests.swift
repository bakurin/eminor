#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct PreviewHitTests {
        private static let body = "- [ ] task [site](a.md)\n"

        private static func document(_ body: String = body) -> PreviewDocument {
            PreviewRenderer().render(body)
        }

        private func offset(of target: String, in text: String) -> Int {
            (text as NSString).range(of: target).location
        }

        @Test func hitsTheCheckboxSymbol() throws {
            let document = Self.document()
            let box = try #require(document.checkboxes.first)
            let hit = PreviewHit.at(displayOffset: box.displayOffset, in: document)
            #expect(hit.checkbox == box.source)
            #expect(hit.link == nil)
        }

        @Test func hitsTheLinkText() throws {
            let document = Self.document()
            let hit = PreviewHit.at(displayOffset: offset(of: "site", in: document.text) + 2, in: document)
            #expect(hit.link?.destination == "a.md")
            #expect(hit.checkbox == nil)
        }

        @Test func missesPlainTextAndTheEndOfARange() throws {
            let document = Self.document()
            let link = try #require(document.links.first)
            #expect(PreviewHit.at(displayOffset: NSMaxRange(link.range), in: document).link == nil)
            #expect(
                PreviewHit.at(displayOffset: offset(of: "task", in: document.text), in: document)
                    == PreviewHit(checkbox: nil, link: nil)
            )
        }

        @Test func toggleEditFlipsTheCheckboxWhenCurrent() throws {
            let document = Self.document()
            let box = try #require(document.checkboxes.first).source
            let edit = PreviewHit.toggleEdit(for: box, documentGeneration: 3, currentGeneration: 3, body: Self.body)
            #expect(edit == TextEdit(range: NSRange(location: 3, length: 1), replacement: "x"))
        }

        @Test func toggleEditIsRefusedForAStaleGeneration() throws {
            let box = try #require(Self.document().checkboxes.first).source
            #expect(
                PreviewHit.toggleEdit(for: box, documentGeneration: 2, currentGeneration: 3, body: Self.body) == nil
            )
        }

        @Test func toggleEditIsRefusedWhenTheCheckboxVanished() throws {
            let box = try #require(Self.document().checkboxes.first).source
            #expect(
                PreviewHit.toggleEdit(for: box, documentGeneration: 1, currentGeneration: 1, body: "- [y] task\n")
                    == nil
            )
        }
    }
#endif
