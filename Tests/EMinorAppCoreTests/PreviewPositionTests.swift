#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct PreviewPositionTests {
        private let body = "# Title\n\nfirst paragraph\n\n- item one\n- item two\n"

        private var document: PreviewDocument {
            PreviewRenderer().render(body)
        }

        private func sourceStart(of text: String) -> Int {
            (body as NSString).range(of: text).location
        }

        @Test func aSourceOffsetInsideABlockMapsToTheBlockStart() {
            let document = document
            let inside = sourceStart(of: "paragraph")
            let offset = PreviewPosition.displayOffset(forSourceOffset: inside, in: document)

            #expect(offset == (document.text as NSString).range(of: "first paragraph").location)
        }

        @Test func aDisplayOffsetInsideABlockMapsToTheBlockSourceStart() {
            let document = document
            let inside = (document.text as NSString).range(of: "paragraph").location

            #expect(PreviewPosition.sourceOffset(forDisplayOffset: inside, in: document) == sourceStart(of: "first"))
        }

        @Test func roundTripsToTheSameBlock() {
            let document = document
            for block in document.blocks {
                let source = PreviewPosition.sourceOffset(forDisplayOffset: block.displayRange.location, in: document)
                #expect(
                    PreviewPosition.displayOffset(forSourceOffset: source, in: document) == block.displayRange.location
                )
            }
        }

        @Test func aPositionBetweenBlocksMapsToTheBlockBefore() {
            let document = document
            let gap = sourceStart(of: "first") - 1
            let offset = PreviewPosition.displayOffset(forSourceOffset: gap, in: document)

            #expect(offset == document.blocks[0].displayRange.location)
        }

        @Test func aSourcePositionPastTheEndMapsToTheLastBlock() {
            let document = document
            let offset = PreviewPosition.displayOffset(forSourceOffset: 10_000, in: document)

            #expect(offset == document.blocks.last?.displayRange.location)
        }

        @Test func aVanishedBlockMapsToTheNearestBlockBeforeAfterAnEdit() {
            let edited = "# Title\n\nfirst paragraph\n"
            let document = PreviewRenderer().render(edited)
            let oldOffset = sourceStart(of: "item two")
            let offset = PreviewPosition.displayOffset(forSourceOffset: oldOffset, in: document)

            #expect(offset == document.blocks.last?.displayRange.location)
        }

        @Test func aDocumentWithoutBlocksMapsToZero() {
            let document = PreviewRenderer().render("")

            #expect(PreviewPosition.displayOffset(forSourceOffset: 5, in: document) == 0)
            #expect(PreviewPosition.sourceOffset(forDisplayOffset: 5, in: document) == 0)
        }

        @Test func aNegativeOffsetMapsToTheFirstBlock() {
            let document = document

            #expect(PreviewPosition.displayOffset(forSourceOffset: -1, in: document) == 0)
            #expect(PreviewPosition.sourceOffset(forDisplayOffset: -1, in: document) == 0)
        }
    }
#endif
