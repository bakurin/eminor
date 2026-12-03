#if os(macOS)
    import EMinorCore

    /// Renders note text into a `PreviewDocument` off the main actor.
    ///
    /// One render runs at a time and at most one text waits behind it, so requests made during a render coalesce
    /// into a single follow-up render. A finished render is delivered only when no newer text waits; the view
    /// compares the delivered generation with its own and discards a document that is out of date.
    @MainActor
    public final class PreviewPipeline {
        private struct Request {
            let text: String
            let generation: Int
        }

        private let render: @Sendable (String) -> PreviewDocument
        // A parse runs on a thread of its own, so a slow or blocked one never holds a thread of the shared pool
        private let executor = ThreadExecutor(name: "EMinor.PreviewPipeline")
        private var inFlight: Task<Void, Never>?
        private var pending: Request?

        /// Called on the main actor with a document and the generation its text was requested with.
        public var onRendered: (@MainActor (PreviewDocument, Int) -> Void)?

        public init(render: @escaping @Sendable (String) -> PreviewDocument = PreviewRenderer().render) {
            self.render = render
        }

        /// Renders `text` in the background; replaces any text still waiting for its turn.
        public func request(_ text: String, generation: Int) {
            let request = Request(text: text, generation: generation)
            if inFlight == nil {
                start(request)
            } else {
                pending = request
            }
        }

        /// Renders `text` on the calling actor and drops the waiting text, so a note switch never renders the
        /// previous note's text. A render already in flight still delivers its result, tagged with its own
        /// generation.
        public func renderNow(_ text: String) -> PreviewDocument {
            pending = nil
            return render(text)
        }

        func waitUntilIdle() async {
            while let task = inFlight {
                await task.value
            }
        }

        private func start(_ request: Request) {
            let render = render
            let executor = executor
            // The task holds the pipeline weakly, so dropping the pipeline does not wait for a render
            inFlight = Task { [weak self] in
                let document = await withTaskExecutorPreference(executor) {
                    await Self.render(request.text, with: render)
                }
                self?.finish(document, generation: request.generation)
            }
        }

        private func finish(_ document: PreviewDocument, generation: Int) {
            inFlight = nil
            if let next = pending {
                pending = nil
                start(next)
                return
            }
            onRendered?(document, generation)
        }

        @concurrent
        private static func render(_ text: String, with render: @Sendable (String) -> PreviewDocument) async
            -> PreviewDocument
        {
            render(text)
        }
    }
#endif
