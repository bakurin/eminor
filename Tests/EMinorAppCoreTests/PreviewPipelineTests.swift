#if os(macOS)
    import EMinorCore
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorAppCore

    @MainActor
    @Suite(.serialized)
    struct PreviewPipelineTests {
        private struct Delivery: Equatable {
            let document: PreviewDocument
            let generation: Int
        }

        private final class Deliveries {
            var all: [Delivery] = []
        }

        private func makePipeline(_ renderer: GatedRenderer) -> (PreviewPipeline, Deliveries) {
            let pipeline = PreviewPipeline(render: { renderer.render($0) })
            let deliveries = Deliveries()
            pipeline.onRendered = { document, generation in
                deliveries.all.append(Delivery(document: document, generation: generation))
            }
            return (pipeline, deliveries)
        }

        // A parse that blocks must hold the pipeline's thread, never one of the shared pool's
        @Test func aRequestIsRenderedOnThePipelinesOwnThread() async {
            let threadName = Mutex<String?>(nil)
            let pipeline = PreviewPipeline(render: { text in
                let name = Thread.current.name
                threadName.withLock { $0 = name }
                return PreviewRenderer().render(text)
            })

            pipeline.request("# one\n", generation: 1)
            await pipeline.waitUntilIdle()

            #expect(threadName.withLock { $0 } == "EMinor.PreviewPipeline")
        }

        @Test func requestDeliversItsDocumentAndGeneration() async {
            let renderer = GatedRenderer()
            let (pipeline, deliveries) = makePipeline(renderer)

            pipeline.request("# one\n", generation: 4)
            await pipeline.waitUntilIdle()

            #expect(deliveries.all == [Delivery(document: PreviewRenderer().render("# one\n"), generation: 4)])
        }

        @Test func requestsDuringARenderCoalesceIntoTheNewestText() async {
            let renderer = GatedRenderer()
            let (pipeline, deliveries) = makePipeline(renderer)
            renderer.holdNext()

            pipeline.request("one", generation: 1)
            await renderer.waitUntilHeld()
            pipeline.request("two", generation: 2)
            pipeline.request("three", generation: 3)
            renderer.release()
            await pipeline.waitUntilIdle()

            #expect(renderer.renderedTexts == ["one", "three"])
            #expect(deliveries.all == [Delivery(document: PreviewRenderer().render("three"), generation: 3)])
        }

        @Test func renderNowMatchesTheRendererAndDropsTheWaitingText() async {
            let renderer = GatedRenderer()
            let (pipeline, deliveries) = makePipeline(renderer)
            renderer.holdNext()

            pipeline.request("old", generation: 1)
            await renderer.waitUntilHeld()
            pipeline.request("typed", generation: 2)
            let document = pipeline.renderNow("- [ ] task\n")
            renderer.release()
            await pipeline.waitUntilIdle()

            #expect(document == PreviewRenderer().render("- [ ] task\n"))
            #expect(renderer.renderedTexts == ["old", "- [ ] task\n"])
            #expect(deliveries.all == [Delivery(document: PreviewRenderer().render("old"), generation: 1)])
        }

        @Test func aRequestAfterTheQueueDrainedIsRenderedToo() async {
            let renderer = GatedRenderer()
            let (pipeline, deliveries) = makePipeline(renderer)

            pipeline.request("one", generation: 1)
            await pipeline.waitUntilIdle()
            pipeline.request("two", generation: 2)
            await pipeline.waitUntilIdle()

            #expect(renderer.renderedTexts == ["one", "two"])
            #expect(deliveries.all.map(\.generation) == [1, 2])
        }

        @Test func anInFlightRenderDoesNotKeepThePipelineAlive() async {
            let renderer = GatedRenderer()
            renderer.holdNext()
            var pipeline: PreviewPipeline? = PreviewPipeline(render: { renderer.render($0) })
            weak let weakPipeline = pipeline

            pipeline?.request("held", generation: 1)
            await renderer.waitUntilHeld()
            pipeline = nil

            #expect(weakPipeline == nil)
            renderer.release()
            await renderer.waitUntilReturned()
        }
    }
#endif
