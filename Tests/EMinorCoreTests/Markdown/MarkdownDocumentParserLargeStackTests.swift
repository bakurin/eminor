import Foundation
import Testing

@testable import EMinorCore

struct MarkdownDocumentParserLargeStackTests {
    @Test func returnsTheWorkResult() {
        #expect(MarkdownDocumentParser.LargeStack.run { 42 } == 42)
    }

    @Test func runsOffTheCallingThread() {
        let callerID = ObjectIdentifier(Thread.current)
        let workerID = MarkdownDocumentParser.LargeStack.run { ObjectIdentifier(Thread.current) }
        #expect(workerID != nil)
        #expect(workerID != callerID)
    }
}
