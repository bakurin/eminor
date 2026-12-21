#if os(macOS)
    import EMinorCore
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct StylingPipelineTests {
        private struct Delivery: Equatable {
            let styling: MarkdownStyling
            let generation: Int
            let token: Int
        }

        private final class Deliveries {
            var all: [Delivery] = []
        }

        private func makePipeline(_ styler: GatedStyler) -> (StylingPipeline, Deliveries) {
            let pipeline = StylingPipeline(style: { styler.style($0) })
            let deliveries = Deliveries()
            pipeline.onStyled = { delivery in
                deliveries.all.append(
                    Delivery(styling: delivery.styling, generation: delivery.generation, token: delivery.token)
                )
            }
            return (pipeline, deliveries)
        }

        // A parse that blocks must hold the pipeline's thread, never one of the shared pool's
        @Test func aRequestIsStyledOnThePipelinesOwnThread() async {
            let threadName = Mutex<String?>(nil)
            let pipeline = StylingPipeline(style: { text in
                let name = Thread.current.name
                threadName.withLock { $0 = name }
                return MarkdownStyler().style(text)
            })

            pipeline.request("# one\n", generation: 1)
            await pipeline.waitUntilIdle()

            #expect(threadName.withLock { $0 } == "EMinor.StylingPipeline")
        }

        @Test func requestDeliversItsStylingAndGeneration() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)

            pipeline.request("# one\n", generation: 4)
            await pipeline.waitUntilIdle()

            #expect(deliveries.all == [Delivery(styling: MarkdownStyler().style("# one\n"), generation: 4, token: 0)])
            #expect(styler.styledTexts == ["# one\n"])
        }

        @Test func requestsDuringAParseCoalesceIntoTheNewestTextAndEveryFinishedParseIsDelivered() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)
            styler.holdNext()

            pipeline.request("one", generation: 1)
            await styler.waitUntilHeld()
            pipeline.request("two", generation: 2)
            pipeline.request("three", generation: 3)
            styler.release()
            await pipeline.waitUntilIdle()

            #expect(styler.styledTexts == ["one", "three"])
            #expect(
                deliveries.all == [
                    Delivery(styling: MarkdownStyler().style("one"), generation: 1, token: 0),
                    Delivery(styling: MarkdownStyler().style("three"), generation: 3, token: 0),
                ]
            )
        }

        @Test func aRequestMadeDuringTheFollowUpParseReplacesTheWaitingText() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)
            styler.holdNext()

            pipeline.request("one", generation: 1)
            await styler.waitUntilHeld()
            pipeline.request("two", generation: 2)
            styler.holdNext()
            styler.release()
            await styler.waitUntilHeld()
            pipeline.request("three", generation: 3)
            pipeline.request("four", generation: 4)
            styler.release()
            await pipeline.waitUntilIdle()

            #expect(styler.styledTexts == ["one", "two", "four"])
            #expect(
                deliveries.all == [
                    Delivery(styling: MarkdownStyler().style("one"), generation: 1, token: 0),
                    Delivery(styling: MarkdownStyler().style("two"), generation: 2, token: 0),
                    Delivery(styling: MarkdownStyler().style("four"), generation: 4, token: 0),
                ]
            )
        }

        @Test func styleNowMatchesTheStyler() {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)
            let text = "- [ ] task with **bold** and [link](a.md)\n"

            #expect(pipeline.styleNow(text) == MarkdownStyler().style(text))
            #expect(deliveries.all.isEmpty)
        }

        @Test func styleNowDropsTheWaitingTextAndTheHeldParseStillDeliversItsOwnGeneration() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)
            styler.holdNext()

            pipeline.request("old", generation: 1)
            await styler.waitUntilHeld()
            pipeline.request("typed", generation: 2)
            let styling = pipeline.styleNow("# new\n")
            styler.release()
            await pipeline.waitUntilIdle()

            #expect(styling == MarkdownStyler().style("# new\n"))
            #expect(styler.styledTexts == ["old", "# new\n"])
            #expect(deliveries.all == [Delivery(styling: MarkdownStyler().style("old"), generation: 1, token: 0)])
        }

        @Test func anInFlightParseDoesNotKeepThePipelineAlive() async {
            let styler = GatedStyler()
            styler.holdNext()
            var pipeline: StylingPipeline? = StylingPipeline(style: { styler.style($0) })
            let deliveries = Deliveries()
            pipeline?.onStyled = { delivery in
                deliveries.all.append(
                    Delivery(styling: delivery.styling, generation: delivery.generation, token: delivery.token)
                )
            }
            weak let weakPipeline = pipeline

            pipeline?.request("held", generation: 1)
            await styler.waitUntilHeld()
            pipeline = nil

            #expect(weakPipeline == nil)
            styler.release()
            await styler.waitUntilReturned()
            await Task.yield()
            #expect(deliveries.all.isEmpty)
        }

        @Test func aRequestAfterTheQueueDrainedIsStyledToo() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)

            pipeline.request("one", generation: 1)
            await pipeline.waitUntilIdle()
            pipeline.request("two", generation: 2)
            await pipeline.waitUntilIdle()

            #expect(styler.styledTexts == ["one", "two"])
            #expect(deliveries.all.map(\.generation) == [1, 2])
        }

        @Test func continuousRequestsDeliverEachFinishedParseWithItsGeneration() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)

            for generation in 1...4 {
                styler.holdNext()
                pipeline.request("text \(generation)", generation: generation)
                await styler.waitUntilHeld()
                pipeline.request("typed \(generation)", generation: generation + 10)
                styler.holdNext()
                styler.release()
                await styler.waitUntilHeld()
                styler.release()
                await pipeline.waitUntilIdle()
            }

            #expect(deliveries.all.map(\.generation) == [1, 11, 2, 12, 3, 13, 4, 14])
        }

        @Test func aRestyleUsesItsOwnTokenAndSupersedesTheParsesInFlight() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)
            styler.holdNext()

            pipeline.request("old", generation: 1)
            await styler.waitUntilHeld()
            pipeline.request("typed", generation: 2)
            let token = pipeline.restyle("themed", generation: 2)
            styler.release()
            await pipeline.waitUntilIdle()

            #expect(token == 1)
            #expect(pipeline.restyleToken == 1)
            #expect(styler.styledTexts == ["old", "themed"])
            #expect(deliveries.all == [Delivery(styling: MarkdownStyler().style("themed"), generation: 2, token: 1)])
        }

        @Test func requestsAfterARestyleCarryItsToken() async {
            let styler = GatedStyler()
            let (pipeline, deliveries) = makePipeline(styler)

            pipeline.restyle("themed", generation: 1)
            await pipeline.waitUntilIdle()
            pipeline.request("typed", generation: 2)
            await pipeline.waitUntilIdle()

            #expect(deliveries.all.map(\.token) == [1, 1])
            #expect(deliveries.all.map(\.generation) == [1, 2])
        }

        @Test func aPipelineWithoutAHandlerStylesWithoutDelivering() async {
            let styler = GatedStyler()
            let pipeline = StylingPipeline(style: { styler.style($0) })

            pipeline.request("one", generation: 1)
            await pipeline.waitUntilIdle()
            pipeline.request("two", generation: 2)
            await pipeline.waitUntilIdle()

            #expect(styler.styledTexts == ["one", "two"])
        }
    }
#endif
