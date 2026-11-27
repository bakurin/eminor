#if os(macOS)
    import Carbon.HIToolbox
    import EMinorCore

    /// What a key press means while the shortcut recorder is listening.
    public enum RecordedKey: Equatable, Sendable {
        case shortcut(Shortcut)
        /// Escape without modifiers: stop recording and keep the previous shortcut.
        case cancel
        /// The key has no control, option or command with it.
        case needsModifier
        /// The key cannot be stored as a shortcut, or would not trigger the same key when registered.
        case unsupportedKey
    }

    /// Turns key presses into shortcuts for the recorder.
    public enum ShortcutRecording {
        /// Letters and digits are recorded as the character the key types in `layout`, so the stored shortcut and its
        /// registration (`HotKeyBinding`) agree on the physical key.
        @MainActor
        public static func shortcut(
            keyCode: UInt16,
            modifiers: Set<Shortcut.Modifier>,
            layout: some KeyboardLayout
        ) -> RecordedKey {
            let code = UInt32(keyCode)
            if code == UInt32(kVK_Escape), modifiers.isEmpty {
                return .cancel
            }
            guard let key = key(forKeyCode: code, layout: layout) else {
                return .unsupportedKey
            }
            guard let shortcut = Shortcut(modifiers: modifiers, key: key) else {
                return .needsModifier
            }
            guard isStable(key, keyCode: code, layout: layout) else {
                return .unsupportedKey
            }
            return .shortcut(shortcut)
        }

        @MainActor
        private static func key(forKeyCode code: UInt32, layout: some KeyboardLayout) -> Shortcut.Key? {
            if let fixed = KeyCodes.fixedKey(forKeyCode: code) {
                return fixed
            }
            // A layout that knows the key decides; the ANSI position is only for layouts that do not know it
            guard let character = layout.character(forKeyCode: code) ?? KeyCodes.ansiCharacter(forKeyCode: code) else {
                return nil
            }
            guard character.isASCII else {
                return nil
            }
            // The ASCII check above makes these ranges the whole of the letters and digits
            switch character {
            case "a"..."z", "A"..."Z":
                return .letter(Character(character.lowercased()))
            case "0"..."9":
                return .digit(character)
            default:
                return nil
            }
        }

        // Registration looks the character up again, so a candidate that maps to another key is refused. The control
        // modifier in the probe keeps the option-only refusal out of the way
        @MainActor
        private static func isStable(_ key: Shortcut.Key, keyCode: UInt32, layout: some KeyboardLayout) -> Bool {
            // A key the layout cannot register is an expected outcome, and it means the key is unsupported
            guard let probe = Shortcut(modifiers: [.control], key: key),
                let binding = try? HotKeyBinding(shortcut: probe, layout: layout)
            else {
                return false
            }
            return binding.keyCode == keyCode
        }
    }
#endif
