#if os(macOS)
    import EMinorCore

    /// Restyles note text off the main actor while the user types.
    ///
    /// One parse runs at a time and at most one text waits behind it, so keystrokes made during a parse coalesce into
    /// a single follow-up parse. A finished parse is delivered only when no newer text waits; the view compares the
    /// delivered generation with its own and discards a styling that is out of date.
    @MainActor
    public final class StylingPipeline {
        private struct Request {
            let text: String
            let generation: Int
        }

        private let style: @Sendable (String) -> MarkdownStyling
        // A parse runs on a thread of its own, so a slow or blocked one never holds a thread of the shared pool
        private let executor = ThreadExecutor(name: "EMinor.StylingPipeline")
        private var inFlight: Task<Void, Never>?
        private var pending: Request?

        /// Called on the main actor with a styling and the generation its text was requested with.
        public var onStyled: (@MainActor (MarkdownStyling, Int) -> Void)?

        public init(style: @escaping @Sendable (String) -> MarkdownStyling = MarkdownStyler().style) {
            self.style = style
        }

        /// Styles `text` in the background; replaces any text still waiting for its turn.
        public func request(_ text: String, generation: Int) {
            let request = Request(text: text, generation: generation)
            if inFlight == nil {
                start(request)
            } else {
                pending = request
            }
        }

        /// Styles `text` on the calling actor and drops the waiting text, so a note switch never parses the previous
        /// note's text. A parse already in flight still delivers its result, tagged with its own generation.
        public func styleNow(_ text: String) -> MarkdownStyling {
            pending = nil
            return style(text)
        }

        func waitUntilIdle() async {
            while let task = inFlight {
                await task.value
            }
        }

        private func start(_ request: Request) {
            let style = style
            let executor = executor
            // The task holds the pipeline weakly, so dropping the pipeline does not wait for a parse
            inFlight = Task { [weak self] in
                let styling = await withTaskExecutorPreference(executor) {
                    await Self.parse(request.text, with: style)
                }
                self?.finish(styling, generation: request.generation)
            }
        }

        private func finish(_ styling: MarkdownStyling, generation: Int) {
            inFlight = nil
            if let next = pending {
                pending = nil
                start(next)
                return
            }
            onStyled?(styling, generation)
        }

        @concurrent
        private static func parse(_ text: String, with style: @Sendable (String) -> MarkdownStyling) async
            -> MarkdownStyling
        {
            style(text)
        }
    }
#endif
