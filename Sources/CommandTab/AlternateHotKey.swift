import Carbon.HIToolbox

// Registration and delivery use the application's main event loop.
final class AlternateHotKey {
    var onRelease: (() -> Void)?
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?

    func start(keyCode: UInt32) -> Bool {
        if hotKey != nil { return true }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        let target = GetApplicationEventTarget()
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(target, { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<AlternateHotKey>.fromOpaque(context).takeUnretainedValue()
            shortcut.onRelease?()
            return noErr
        }, 1, &eventType, context, &handler)
        guard installed == noErr else { return false }

        let identifier = EventHotKeyID(signature: 0x434D4454, id: 1)
        let registered = RegisterEventHotKey(keyCode, UInt32(controlKey | optionKey), identifier, target, 0, &hotKey)
        if registered != noErr { stop() }
        return registered == noErr
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    deinit { stop() }
}
