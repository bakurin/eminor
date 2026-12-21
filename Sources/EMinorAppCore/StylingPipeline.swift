#if os(macOS)
    import EMinorCore

    /// Restyles note text off the main actor while the user types.
    ///
    /// One parse runs at a time and at most one text waits behind it, so keystrokes made during a parse coalesce into
    /// a single follow-up parse. Every finished parse is delivered with the generation of the text it parsed, even
    /// when a newer text already waits, so the display lags typing by at most one parse; the receiver shifts a parse
    /// older than its text through the edits since. A restyle supersedes the parses in flight: they finish but are
    /// not delivered.
    @MainActor
    public final class StylingPipeline {
        private struct Request {
            let text: String
            let generation: Int
            let token: Int
        }

        private let style: @Sendable (String) -> MarkdownStyling
        // A parse runs on a thread of its own, so a slow or blocked one never holds a thread of the shared pool
        private let executor = ThreadExecutor(name: "EMinor.StylingPipeline")
        private var inFlight: Task<Void, Never>?
        private var pending: Request?

        /// The token of the latest restyle; plain requests carry the token current when they were made.
        public private(set) var restyleToken = 0

        /// A finished parse.
        public struct Delivery: Sendable {
            public let styling: MarkdownStyling
            /// The generation the parsed text was requested with.
            public let generation: Int
            /// The restyle token current when the text was requested.
            public let token: Int
        }

        /// Called on the main actor with each delivered parse.
        public var onStyled: (@MainActor (Delivery) -> Void)?

        public init(style: @escaping @Sendable (String) -> MarkdownStyling = MarkdownStyler().style) {
            self.style = style
        }

        /// Styles `text` in the background; replaces any text still waiting for its turn.
        public func request(_ text: String, generation: Int) {
            submit(Request(text: text, generation: generation, token: restyleToken))
        }

        /// Styles `text` in the background for a change that makes every stored style unknown, such as a font or
        /// theme change, and returns the token its delivery carries.
        ///
        /// It replaces any text waiting for its turn, and parses already in flight are not delivered.
        @discardableResult
        public func restyle(_ text: String, generation: Int) -> Int {
            restyleToken += 1
            submit(Request(text: text, generation: generation, token: restyleToken))
            return restyleToken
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

        private func submit(_ request: Request) {
            if inFlight == nil {
                start(request)
            } else {
                pending = request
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
                self?.finish(styling, request: request)
            }
        }

        private func finish(_ styling: MarkdownStyling, request: Request) {
            inFlight = nil
            if let next = pending {
                pending = nil
                start(next)
            }
            if request.token == restyleToken {
                onStyled?(Delivery(styling: styling, generation: request.generation, token: request.token))
            }
        }

        @concurrent
        private static func parse(_ text: String, with style: @Sendable (String) -> MarkdownStyling) async
            -> MarkdownStyling
        {
            style(text)
        }
    }
#endif
