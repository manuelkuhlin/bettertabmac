import AppKit
import Carbon

// System-registered shortcuts (Carbon hot keys).
// macOS matches the key combination itself and only notifies BetterTabMac when exactly that
// combination is pressed. BetterTabMac never sees any other keystroke and can never delay typing –
// unlike a keyboard hook (CGEventTap), which every keystroke has to pass through.

final class HotKeys {
    static let shared = HotKeys()
    static let signature: OSType = 0x4254_4142  // "BTAB"

    enum Action: UInt32 { case next = 1, prev, cancel, confirm, up, down }

    private var mainRefs: [EventHotKeyRef] = []
    private var navRefs: [EventHotKeyRef] = []
    private var enabled = false

    func installHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &id)
            if err == noErr && id.signature == HotKeys.signature { HotKeys.shared.pressed(id.id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Start listening for the shortcut (called once the Accessibility permission is there).
    @discardableResult
    func enable(_ hk: Hotkey) -> Bool {
        enabled = true
        return update(hk)
    }

    /// (Re-)registers the shortcut and its ⇧ variant (backwards). false = could not be registered.
    @discardableResult
    func update(_ hk: Hotkey) -> Bool {
        unregister(&mainRefs)
        guard enabled else { return true }
        let mods = hk.carbonModifiers
        let ok = register(hk.keyCode, mods, .next, &mainRefs)
        register(hk.keyCode, mods | UInt32(shiftKey), .prev, &mainRefs)
        return ok
    }

    /// Temporarily release the shortcut (while a new one is being recorded).
    func suspend() { unregister(&mainRefs) }

    /// Esc / ↩ / arrow keys – only registered while the switcher list is open.
    func registerNavigation(for hk: Hotkey) {
        let mods = hk.carbonModifiers
        let keys: [(Int64, Action)] = [(53, .cancel), (36, .confirm), (76, .confirm),
                                       (126, .up), (123, .up), (125, .down), (124, .down)]
        for (key, action) in keys where key != hk.keyCode { register(key, mods, action, &navRefs) }
    }

    func unregisterNavigation() { unregister(&navRefs) }

    // MARK: private

    @discardableResult
    private func register(_ key: Int64, _ mods: UInt32, _ action: Action, _ refs: inout [EventHotKeyRef]) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: HotKeys.signature, id: action.rawValue)
        guard RegisterEventHotKey(UInt32(key), mods, id, GetEventDispatcherTarget(), 0, &ref) == noErr,
              let ref else { return false }
        refs.append(ref)
        return true
    }

    private func unregister(_ refs: inout [EventHotKeyRef]) {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }

    fileprivate func pressed(_ raw: UInt32) {
        guard let action = Action(rawValue: raw) else { return }
        let s = Switcher.shared
        switch action {
        case .next: s.open(reverse: false)   // open() moves forward if the list is already open
        case .prev: s.open(reverse: true)
        case .cancel: s.cancel()
        case .confirm: s.confirm()
        case .up: s.move(-1)
        case .down: s.move(1)
        }
    }
}

extension Hotkey {
    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if mods.contains(.maskCommand) { m |= UInt32(cmdKey) }
        if mods.contains(.maskAlternate) { m |= UInt32(optionKey) }
        if mods.contains(.maskControl) { m |= UInt32(controlKey) }
        return m
    }
}
