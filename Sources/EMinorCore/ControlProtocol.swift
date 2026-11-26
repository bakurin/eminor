/// Constants of the control protocol described in `docs/spec/control-protocol.md`.
public enum ControlProtocol {
    /// The protocol version this implementation speaks.
    public static let version = 1

    /// The largest request in bytes, not counting the terminating `\n`. The transport enforces it.
    public static let maximumRequestSize = 1_048_576
}
