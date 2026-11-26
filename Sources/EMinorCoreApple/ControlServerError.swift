#if canImport(Darwin)
    /// Why a ``ControlServer`` could not start.
    public enum ControlServerError: Error, Equatable, Sendable {
        /// The socket path does not fit in `sun_path`.
        case pathTooLong
        /// The directory for the socket could not be created.
        case directoryNotCreated
        /// Binding or listening failed.
        case listenFailed
        /// A file that is not a socket exists at the socket path; it is left untouched.
        case pathOccupied
        /// Another instance answered on the socket path.
        case anotherInstanceRunning
        /// A socket at the path accepts connections but gave no valid answer, so it is not stale.
        case socketInUse
        /// `start()` was called on a server that is already running.
        case alreadyStarted
    }
#endif
