// How long the CLI waits for the app: for the reply to a request, and for the answer to a `ping` while the app starts
public struct ControlTimeouts: Sendable, Equatable {
    public var reply: Duration
    public var ping: Duration

    public init(reply: Duration, ping: Duration) {
        self.reply = reply
        self.ping = ping
    }
}
