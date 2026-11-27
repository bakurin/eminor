#if os(macOS)
    import Carbon.HIToolbox
    import EMinorCore

    /// A shortcut translated to what Carbon's `RegisterEventHotKey` takes.
    public struct HotKeyBinding: Equatable, Sendable {
        public let modifiers: UInt32
        public let keyCode: UInt32

        /// Letters and digits are found in `layout`, so the shortcut follows the character on the keycap; when the
        /// layout has no such key they use the US position. Other keys have fixed codes.
        @MainActor
        public init(shortcut: Shortcut, layout: some KeyboardLayout) throws(HotKeyBindingError) {
            let isOptionOnly =
                shortcut.modifiers.contains(.option) && shortcut.modifiers.isDisjoint(with: [.control, .command])
            guard !isOptionOnly else {
                throw .optionOnly
            }
            modifiers = shortcut.modifiers.reduce(0) { $0 | $1.carbonMask }
            switch shortcut.key {
            case .letter(let character), .digit(let character):
                keyCode = layout.keyCode(typing: character) ?? KeyCodes.usPosition(of: character) ?? 0
            case .function(let number):
                keyCode = KeyCodes.functionKeyCode(number) ?? 0
            case .space:
                keyCode = UInt32(kVK_Space)
            case .return:
                keyCode = UInt32(kVK_Return)
            case .tab:
                keyCode = UInt32(kVK_Tab)
            case .escape:
                keyCode = UInt32(kVK_Escape)
            case .up:
                keyCode = UInt32(kVK_UpArrow)
            case .down:
                keyCode = UInt32(kVK_DownArrow)
            case .left:
                keyCode = UInt32(kVK_LeftArrow)
            case .right:
                keyCode = UInt32(kVK_RightArrow)
            }
        }
    }

    extension Shortcut.Modifier {
        fileprivate var carbonMask: UInt32 {
            switch self {
            case .control:
                UInt32(controlKey)
            case .option:
                UInt32(optionKey)
            case .shift:
                UInt32(shiftKey)
            case .command:
                UInt32(cmdKey)
            }
        }
    }
#endif
