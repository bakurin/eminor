#if os(macOS)
    import Carbon.HIToolbox

    /// Finds the physical key that types a character in the current keyboard layout.
    @MainActor
    public protocol KeyboardLayout {
        /// The key code of the key that types `character` without modifiers, or `nil` when the layout has none.
        func keyCode(typing character: Character) -> UInt32?
    }

    /// The ASCII-capable layout the user currently types with.
    @MainActor
    public struct LiveKeyboardLayout: KeyboardLayout {
        public init() {}

        public func keyCode(typing character: Character) -> UInt32? {
            guard
                let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
                let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else {
                return nil
            }
            let layoutData = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(layoutData) else {
                return nil
            }
            return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
                (UInt16(0)..<128).first { code in
                    typedCharacter(forKeyCode: code, layout: layout) == character
                }
                .map(UInt32.init)
            }
        }

        private func typedCharacter(forKeyCode code: UInt16, layout: UnsafePointer<UCKeyboardLayout>) -> Character? {
            var deadKeyState: UInt32 = 0
            var buffer = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(
                layout,
                code,
                UInt16(kUCKeyActionDown),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                buffer.count,
                &length,
                &buffer
            )
            guard status == noErr, length == 1, let scalar = Unicode.Scalar(buffer[0]) else {
                return nil
            }
            return Character(scalar)
        }
    }
#endif
