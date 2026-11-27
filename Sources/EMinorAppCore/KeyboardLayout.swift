#if os(macOS)
    import Carbon.HIToolbox

    /// Finds the physical key that types a character in the current keyboard layout.
    @MainActor
    public protocol KeyboardLayout {
        /// The key code of the key that types `character` without modifiers, or `nil` when the layout has none.
        func keyCode(typing character: Character) -> UInt32?

        /// The character the key with `keyCode` types without modifiers, or `nil` when the layout has no such key or
        /// it types no single character.
        func character(forKeyCode keyCode: UInt32) -> Character?
    }

    /// The ASCII-capable layout the user currently types with.
    @MainActor
    public struct LiveKeyboardLayout: KeyboardLayout {
        public init() {}

        public func keyCode(typing character: Character) -> UInt32? {
            withLayout { layout in
                (UInt16(0)..<128).first { code in
                    typedCharacter(forKeyCode: code, layout: layout) == character
                }
                .map(UInt32.init)
            } ?? nil
        }

        public func character(forKeyCode keyCode: UInt32) -> Character? {
            guard let code = UInt16(exactly: keyCode) else {
                return nil
            }
            return withLayout { layout in typedCharacter(forKeyCode: code, layout: layout) } ?? nil
        }

        private func withLayout<Result>(_ body: (UnsafePointer<UCKeyboardLayout>) -> Result) -> Result? {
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
            return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1, body)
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
