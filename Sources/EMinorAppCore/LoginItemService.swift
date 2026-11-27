#if os(macOS)
    /// Whether the app starts at login, as the system reports it.
    public enum LoginItemStatus: Sendable, Equatable {
        case enabled
        case disabled
        /// Registered, but the user has to allow it in System Settings.
        case requiresApproval
        /// The system has no login item for the app yet.
        case notFound
    }

    /// The system's login item registration for the app.
    @MainActor
    public protocol LoginItemService: AnyObject {
        var status: LoginItemStatus { get }

        func register() throws
        func unregister() throws

        /// Opens the system's Login Items settings.
        func openSystemSettings()
    }
#endif
