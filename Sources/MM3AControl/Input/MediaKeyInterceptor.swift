import AppKit
import ApplicationServices
import Foundation

/// Intercepts macOS hardware media volume keys (F10/F11/F12) via `CGEvent.tapCreate` when Accessibility permission is granted.
final class MediaKeyInterceptor: @unchecked Sendable {
    enum KeyAction: Sendable {
        case volumeUp(fine: Bool)
        case volumeDown(fine: Bool)
        case muteToggle
    }

    var onKeyAction: (@Sendable (KeyAction) -> Void)?
    var shouldIntercept: (@Sendable () -> Bool)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private static let nxSysdefinedType: UInt32 = 14
    private static let keyTypeSoundUp = 0
    private static let keyTypeSoundDown = 1
    private static let keyTypeMute = 7

    deinit {
        stop()
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    @discardableResult
    func start() -> Bool {
        if eventTap != nil {
            return true
        }
        guard Self.isAccessibilityTrusted(prompt: false) else {
            return false
        }

        let mask = CGEventMask(1 << Self.nxSysdefinedType)
        let ctx = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }
                let interceptor = Unmanaged<MediaKeyInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
                return interceptor.handleEvent(type: type, event: event)
            },
            userInfo: ctx
        ) else {
            AppLog.warning("CGEvent.tapCreate failed despite Accessibility trust", category: .input)
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        AppLog.info("Media key event tap started", category: .input)
        return true
    }

    @discardableResult
    func ensureEnabled() -> Bool {
        guard let tap = eventTap else {
            return start()
        }
        if !CGEvent.tapIsEnabled(tap: tap) {
            AppLog.warning("Media key event tap was disabled; re-enabling", category: .input)
            CGEvent.tapEnable(tap: tap, enable: true)
            if !CGEvent.tapIsEnabled(tap: tap) {
                stop()
                return start()
            }
        }
        return true
    }

    func stop() {
        let hadTap = (eventTap != nil)
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if hadTap {
            AppLog.info("Media key event tap stopped", category: .input)
        }
    }

    var isRunning: Bool {
        eventTap != nil
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            AppLog.warning("Media key event tap disabled (\(type.rawValue)); re-enabling", category: .input)
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type.rawValue == Self.nxSysdefinedType,
              let shouldIntercept, shouldIntercept() else {
            return Unmanaged.passUnretained(event)
        }

        // Convert on current thread safely to inspect subtype & data1.
        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = Int((data1 & 0xFFFF0000) >> 16)
        let keyFlags = Int(data1 & 0x0000FFFF)
        let keyState = (keyFlags & 0xFF00) >> 8
        let isKeyDown = (keyState == 0x0A)
        let isRepeat = (keyFlags & 0x0001) != 0

        guard keyCode == Self.keyTypeSoundUp || keyCode == Self.keyTypeSoundDown || keyCode == Self.keyTypeMute else {
            return Unmanaged.passUnretained(event)
        }

        // Swallow both key-down and key-up for intercepted media volume keys so macOS does not show the prohibited HUD.
        if isKeyDown {
            let flags = event.flags
            let fine = flags.contains(.maskAlternate) && flags.contains(.maskShift)

            switch keyCode {
            case Self.keyTypeSoundUp:
                onKeyAction?(.volumeUp(fine: fine))
            case Self.keyTypeSoundDown:
                onKeyAction?(.volumeDown(fine: fine))
            case Self.keyTypeMute:
                if !isRepeat {
                    onKeyAction?(.muteToggle)
                }
            default:
                break
            }
        }

        return nil
    }
}
