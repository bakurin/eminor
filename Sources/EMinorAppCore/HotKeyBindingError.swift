#if os(macOS)
    public enum HotKeyBindingError: Error, Equatable {
        /// macOS refuses global shortcuts whose only modifiers are Option or Option and Shift.
        case optionOnly
    }
#endif
