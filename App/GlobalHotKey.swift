import AppKit
import Carbon.HIToolbox
import EMinorAppCore
import EMinorCore

@MainActor
final class GlobalHotKey {
    private static let signature: OSType = 0x454D_4E52
    private static let identifier: UInt32 = 1

    private let onPress: @MainActor () -> Void
    private let onProblem: @MainActor (MenuModel.HotKeyProblem?) -> Void
    private var shortcut: Shortcut?
    private var hotKeyRef: EventHotKeyRef?
    private var inputSourceTask: Task<Void, Never>?

    init(
        onPress: @escaping @MainActor () -> Void,
        onProblem: @escaping @MainActor (MenuModel.HotKeyProblem?) -> Void
    ) {
        self.onPress = onPress
        self.onProblem = onProblem
        installEventHandler()
        observeInputSourceChanges()
    }

    @discardableResult
    func register(_ newShortcut: Shortcut?) -> MenuModel.HotKeyProblem? {
        shortcut = newShortcut
        unregister()
        guard let newShortcut else {
            onProblem(nil)
            return nil
        }
        let binding: HotKeyBinding
        do {
            binding = try HotKeyBinding(shortcut: newShortcut, layout: LiveKeyboardLayout())
        } catch {
            onProblem(.optionOnly)
            return .optionOnly
        }
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        let problem: MenuModel.HotKeyProblem? = status == noErr ? nil : .unavailable
        onProblem(problem)
        return problem
    }

    // MARK: Private helpers

    fileprivate func fire() {
        onPress()
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            nil
        )
    }

    private func observeInputSourceChanges() {
        let name = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        inputSourceTask = Task { [weak self] in
            for await _ in DistributedNotificationCenter.default().notifications(named: name) {
                guard let self else {
                    return
                }
                register(shortcut)
            }
        }
    }
}

// Carbon delivers hot key events on the main thread, so the main actor isolation assumed here holds
private let hotKeyEventHandler: EventHandlerUPP = { _, _, userData in
    guard let userData else {
        return OSStatus(eventNotHandledErr)
    }
    let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
    MainActor.assumeIsolated {
        hotKey.fire()
    }
    return noErr
}
