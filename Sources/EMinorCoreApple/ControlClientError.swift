#if canImport(Darwin)
    /// Why a ``ControlClient`` could not complete an exchange.
    public enum ControlClientError: Error, Equatable, Sendable {
        /// Nothing listens at the socket path: the file is missing or no process accepts connections on it.
        case unreachable
        /// Connecting failed for another reason; carries the `errno` value.
        case connectFailed(Int32)
        /// No complete reply arrived before the deadline.
        case timedOut
        /// The connection ended before a complete reply line arrived.
        case connectionClosed
        /// The reply is not a response the protocol defines.
        case invalidReply
        /// The socket path does not fit in `sun_path`.
        case pathTooLong
    }
#endif
