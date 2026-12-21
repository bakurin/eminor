import Foundation
import Testing

@testable import EMinorCore

struct StyleRunsTests {
    private func run(_ location: Int, _ length: Int, _ kinds: SpanKinds) -> StyleRun {
        StyleRun(range: NSRange(location: location, length: length), kinds: kinds)
    }

    private func current(_ runs: (Int, Int, SpanKinds?)...) -> [(range: NSRange, kinds: SpanKinds?)] {
        runs.map { (NSRange(location: $0.0, length: $0.1), $0.2) }
    }

    @Test func flattenWithoutSpansIsOnePlainRun() {
        #expect(StyleRuns.flatten(spans: [], length: 5) == [run(0, 5, [])])
    }

    @Test func flattenOfEmptyTextIsEmpty() {
        #expect(StyleRuns.flatten(spans: [run(0, 3, .strong)], length: 0).isEmpty)
    }

    @Test(arguments: [(0, 10), (0, 4), (3, 4), (6, 4), (3, 40), (-5, 8), (4, 0), (12, 3)])
    func flattenOfOneSpanSplitsTheTextAroundIt(location: Int, length: Int) {
        let start = min(max(location, 0), 10)
        let end = min(max(location + length, 0), 10)
        var expected: [StyleRun] = []
        if start >= end {
            expected = [run(0, 10, [])]
        } else {
            if start > 0 { expected.append(run(0, start, [])) }
            expected.append(run(start, end - start, .strong))
            if end < 10 { expected.append(run(end, 10 - end, [])) }
        }
        #expect(StyleRuns.flatten(spans: [run(location, length, .strong)], length: 10) == expected)
    }

    @Test func flattenOfASpanWithoutKindsIsOnePlainRun() {
        #expect(StyleRuns.flatten(spans: [run(2, 3, [])], length: 6) == [run(0, 6, [])])
    }

    @Test func flattenNestedSpansCombineKinds() {
        let runs = StyleRuns.flatten(spans: [run(0, 10, .heading1), run(2, 4, .strong)], length: 10)
        #expect(runs == [run(0, 2, .heading1), run(2, 4, [.heading1, .strong]), run(6, 4, .heading1)])
    }

    @Test func flattenPartialOverlap() {
        let runs = StyleRuns.flatten(spans: [run(0, 6, .strong), run(4, 6, .emphasis)], length: 10)
        #expect(runs == [run(0, 4, .strong), run(4, 2, [.strong, .emphasis]), run(6, 4, .emphasis)])
    }

    @Test func flattenMergesAdjacentRunsWithEqualKinds() {
        let runs = StyleRuns.flatten(spans: [run(0, 3, .strong), run(3, 3, .strong)], length: 8)
        #expect(runs == [run(0, 6, .strong), run(6, 2, [])])
    }

    @Test func flattenMergesAcrossAnInvisibleBoundary() {
        let runs = StyleRuns.flatten(spans: [run(0, 6, .strong), run(2, 2, .strong)], length: 6)
        #expect(runs == [run(0, 6, .strong)])
    }

    @Test func flattenDropsEmptySpans() {
        let runs = StyleRuns.flatten(spans: [run(2, 0, .strong), run(3, 2, [])], length: 6)
        #expect(runs == [run(0, 6, [])])
    }

    @Test func flattenClampsSpansToTheLength() {
        let runs = StyleRuns.flatten(spans: [run(-3, 5, .strong), run(4, 10, .emphasis), run(20, 2, .link)], length: 6)
        #expect(runs == [run(0, 2, .strong), run(2, 2, []), run(4, 2, .emphasis)])
    }

    @Test func flattenCoversTheWholeLengthWithoutGaps() {
        let runs = StyleRuns.flatten(spans: [run(1, 2, .strong), run(5, 1, .link)], length: 8)
        #expect(runs == [run(0, 1, []), run(1, 2, .strong), run(3, 2, []), run(5, 1, .link), run(6, 2, [])])
    }

    @Test func differencesOfIdenticalRunsIsEmpty() {
        let target = [run(0, 3, []), run(3, 2, .strong)]
        let result = StyleRuns.differences(current: current((0, 3, []), (3, 2, .strong)), target: target)
        #expect(result.isEmpty)
    }

    @Test func differencesReportsOneChangedRunInTheMiddle() {
        let target = [run(0, 3, []), run(3, 2, .strong), run(5, 3, [])]
        let result = StyleRuns.differences(current: current((0, 3, []), (3, 2, .emphasis), (5, 3, [])), target: target)
        #expect(result == [run(3, 2, .strong)])
    }

    @Test func differencesAfterInsertedTextClipsToTheTarget() {
        let target = [run(0, 4, []), run(4, 3, .strong), run(7, 2, [])]
        let result = StyleRuns.differences(current: current((0, 2, []), (2, 3, .strong), (5, 2, [])), target: target)
        #expect(result == [run(2, 2, []), run(5, 2, .strong), run(7, 2, [])])
    }

    @Test func differencesWhenCurrentIsShorterReportsTheMissingTail() {
        let target = [run(0, 3, []), run(3, 3, .strong)]
        let result = StyleRuns.differences(current: current((0, 3, [])), target: target)
        #expect(result == [run(3, 3, .strong)])
    }

    @Test func differencesWhenCurrentIsLongerIgnoresTheExcess() {
        let target = [run(0, 3, [])]
        let result = StyleRuns.differences(current: current((0, 3, []), (3, 4, .strong)), target: target)
        #expect(result.isEmpty)
    }

    @Test func differencesOfUnknownTextReportsEveryTargetRun() {
        let target = [run(0, 3, []), run(3, 2, .strong), run(5, 1, [])]
        let result = StyleRuns.differences(current: current((0, 6, nil)), target: target)
        #expect(result == target)
    }

    @Test func differencesWithNoCurrentRunsReportsEveryTargetRun() {
        let target = [run(0, 3, []), run(3, 2, .strong)]
        #expect(StyleRuns.differences(current: [], target: target) == target)
    }

    @Test func differencesReportsAnUnknownStretchInsideKnownRuns() {
        let target = [run(0, 10, [])]
        let result = StyleRuns.differences(current: current((0, 4, []), (4, 2, nil), (6, 4, [])), target: target)
        #expect(result == [run(4, 2, [])])
    }

    @Test func differencesReportsAnUncoveredGapBetweenKnownRuns() {
        let target = [run(0, 6, [])]
        let result = StyleRuns.differences(current: current((0, 2, []), (4, 2, [])), target: target)
        #expect(result == [run(2, 2, [])])
    }

    @Test func differencesMergesAdjacentChangedRunsWithEqualKinds() {
        let target = [run(0, 6, .strong)]
        let result = StyleRuns.differences(current: current((0, 2, []), (2, 2, .strong), (4, 2, [])), target: target)
        #expect(result == [run(0, 2, .strong), run(4, 2, .strong)])
    }

    @Test func differencesMergesTouchingChangedParts() {
        let target = [run(0, 6, .strong)]
        let result = StyleRuns.differences(current: current((0, 3, []), (3, 3, .emphasis)), target: target)
        #expect(result == [run(0, 6, .strong)])
    }
}
