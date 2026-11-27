#if os(macOS)
    public enum CommandLineToolInstallResult: Equatable, Sendable {
        case linked
        case alreadyInstalled
    }
#endif
