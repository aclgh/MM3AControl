import AppKit
import Carbon.HIToolbox
import Foundation

struct HotKeyBinding: Codable, Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let displayString: String

    static func from(event: NSEvent) -> HotKeyBinding? {
        let code = UInt32(event.keyCode)
        // Reject bare modifier keys
        let modifierOnlyKeyCodes: Set<UInt32> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if modifierOnlyKeyCodes.contains(code) {
            return nil
        }

        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let hasPrimaryMod = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)
        let isFKey = functionKeyNames[code] != nil
        guard hasPrimaryMod || isFKey else {
            return nil
        }

        let carbonMods = carbonModifiers(from: flags)
        let display = formatDisplay(keyCode: code, modifiers: flags)
        return HotKeyBinding(keyCode: code, carbonModifiers: carbonMods, displayString: display)
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return mods
    }

    private static func formatDisplay(keyCode: UInt32, modifiers: NSEvent.ModifierFlags) -> String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        result += keyName(for: keyCode)
        return result
    }

    private static let functionKeyNames: [UInt32: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20"
    ]

    private static let specialKeyNames: [UInt32: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 71: "⌧", 76: "⌤",
        115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    private static let ansiKeyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
        50: "`"
    ]

    private static func keyName(for keyCode: UInt32) -> String {
        if let f = functionKeyNames[keyCode] { return f }
        if let s = specialKeyNames[keyCode] { return s }
        if let a = ansiKeyNames[keyCode] { return a }
        return "#\(keyCode)"
    }
}

enum HotKeyAction: UInt32, CaseIterable, Sendable {
    case volumeUp = 1
    case volumeDown = 2
    case muteToggle = 3
}

/// Manages global Carbon hotkeys (`RegisterEventHotKey`) which work without Accessibility permission.
@MainActor
final class HotKeyManager {
    var onAction: ((HotKeyAction) -> Void)?

    private static let signature: OSType = 0x4D4D3341 // 'MM3A'
    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotKeyAction: EventHotKeyRef] = [:]
    private var currentBindings: [HotKeyAction: HotKeyBinding] = [:]
    private var isSuspended = false

    deinit {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    func update(bindings: [HotKeyAction: HotKeyBinding]) {
        currentBindings = bindings
        applyRegistration()
    }

    func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        applyRegistration()
    }

    func stop() {
        currentBindings.removeAll()
        unregisterAll()
    }

    private func applyRegistration() {
        unregisterAll()
        guard !isSuspended, !currentBindings.isEmpty else { return }
        ensureHandlerInstalled()

        for (action, binding) in currentBindings {
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs[action] = ref
                AppLog.info("Registered global hotkey \(action) -> \(binding.displayString)", category: .input)
            } else {
                AppLog.warning("Failed to register hotkey \(action) (\(binding.displayString)): status=\(status)", category: .input)
            }
        }
    }

    private func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func ensureHandlerInstalled() {
        guard handlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr,
                      hotKeyID.signature == HotKeyManager.signature,
                      let action = HotKeyAction(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.onAction?(action)
                }
                return noErr
            },
            1,
            &eventSpec,
            userData,
            &handlerRef
        )
        if status != noErr {
            AppLog.error("InstallEventHandler failed: status=\(status)", category: .input)
        }
    }
}
