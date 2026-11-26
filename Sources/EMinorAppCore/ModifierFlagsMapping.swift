#if os(macOS)
    import AppKit
    import EMinorCore

    extension Set where Element == Shortcut.Modifier {
        /// The modifiers held according to an event's `flags`; Caps Lock, Fn and device bits are ignored.
        public init(_ flags: NSEvent.ModifierFlags) {
            self.init()
            let mapping: [(NSEvent.ModifierFlags, Shortcut.Modifier)] = [
                (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
            ]
            for (flag, modifier) in mapping where flags.contains(flag) {
                insert(modifier)
            }
        }
    }
#endif
