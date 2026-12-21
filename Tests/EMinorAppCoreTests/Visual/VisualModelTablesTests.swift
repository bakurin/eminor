#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelTablesTests {
        private static let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"

        @Test func aTableIsFoundByItsIdentity() throws {
            let edited = EditedText("intro\n\n\(Self.table)\n\(Self.table.replacingOccurrences(of: "1", with: "3"))")
            let tables = try #require(edited.model.styling?.visual.tables)

            #expect(tables.count == 2)
            for table in tables {
                #expect(edited.model.table(for: table.blockID) == table)
            }
            #expect(edited.model.table(for: .block(.table, ordinal: 5)) == nil)
        }

        @Test func aTableRenumberedByATableAboveIsTheSameGrid() {
            var edited = EditedText("intro\n\n\(Self.table)")
            let inserted = "| x |\n|---|\n| y |\n\n"
            edited.insert(inserted, at: 0)
            let previous = edited.model
            edited.land()
            let offset = ("intro\n\n" as NSString).length + (inserted as NSString).length

            #expect(previous.state(at: offset) != edited.model.state(at: offset))
            #expect(edited.model.drawsSameGrid(as: previous, at: offset))
            #expect(!edited.model.drawsSameGrid(as: previous, at: 0))
        }

        @Test func aTableWithOtherContentIsAnotherGrid() {
            let one = EditedText(Self.table)
            let other = EditedText(Self.table.replacingOccurrences(of: "2", with: "9"))

            #expect(!one.model.drawsSameGrid(as: other.model, at: 0))
            #expect(one.model.drawsSameGrid(as: one.model, at: 0))
        }

        @Test func aBlockRangeCoversAllItsLines() throws {
            let edited = EditedText("intro\n\n\(Self.table)\nafter\n")
            let identity = try #require(edited.model.styling?.visual.tables.first?.blockID)
            let start = ("intro\n\n" as NSString).length

            #expect(
                edited.model.blockRange(of: identity)
                    == NSRange(location: start, length: (Self.table as NSString).length)
            )
            #expect(edited.model.blockRange(of: .block(.table, ordinal: 4)) == nil)
        }

        @Test func aBlockRangeMovesWithEditsAbove() throws {
            var edited = EditedText("intro\n\n\(Self.table)")
            let identity = try #require(edited.model.styling?.visual.tables.first?.blockID)
            edited.insert("more ", at: 0)
            let start = ("more intro\n\n" as NSString).length

            #expect(
                edited.model.blockRange(of: identity)
                    == NSRange(location: start, length: (Self.table as NSString).length)
            )
        }

        @Test func aRevealedTableIsNotAGrid() throws {
            let edited = EditedText(Self.table)
            let identity = try #require(edited.model.styling?.visual.tables.first?.blockID)

            #expect(!edited.model.drawsSameGrid(as: edited.model, at: 0, revealed: [identity]))
            #expect(!edited.model.drawsSameGrid(as: edited.model, at: 0, previousRevealed: [identity]))
        }

        @Test func aCharacterThatIsNotAGridIsNotTheSameGrid() {
            let edited = EditedText("text\n\n\(Self.table)")

            #expect(!edited.model.drawsSameGrid(as: edited.model, at: 0))
        }
    }
#endif
