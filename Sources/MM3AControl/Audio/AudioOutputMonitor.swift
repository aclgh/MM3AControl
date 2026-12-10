import CoreAudio
import Foundation

/// Monitors the macOS default CoreAudio output device so keyboard interception can target MM3A cleanly.
final class AudioOutputMonitor: @unchecked Sendable {
    var onDefaultOutputChanged: (@Sendable (String?, Bool) -> Void)?

    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let queue = DispatchQueue(label: "com.aclgh.MM3AControl.coreaudio")

    deinit {
        stop()
    }

    func start() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let info = Self.currentDefaultOutputInfo()
            AppLog.info("Default CoreAudio output changed: \(info.name ?? "nil") (isMM3A=\(info.isMM3A))", category: .audio)
            self.onDefaultOutputChanged?(info.name, info.isMM3A)
        }
        self.listenerBlock = block

        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            queue,
            block
        )

        let initial = Self.currentDefaultOutputInfo()
        AppLog.info("Initial CoreAudio output: \(initial.name ?? "nil") (isMM3A=\(initial.isMM3A))", category: .audio)
        onDefaultOutputChanged?(initial.name, initial.isMM3A)
    }

    func stop() {
        guard let block = listenerBlock else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            queue,
            block
        )
        listenerBlock = nil
    }

    static func currentDefaultOutputInfo() -> (name: String?, isMM3A: Bool) {
        var devID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        guard st == noErr, devID != kAudioObjectUnknown else {
            return (nil, false)
        }

        var namePtr: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let nameSt = withUnsafeMutablePointer(to: &namePtr) { ptr in
            AudioObjectGetPropertyData(devID, &nameAddr, 0, nil, &nameSize, ptr)
        }
        guard let name = (nameSt == noErr ? namePtr?.takeRetainedValue() as String? : nil) else {
            return (nil, false)
        }

        // Confirm USB transport when available, or match MOONDROP MM3A name.
        var transport: UInt32 = 0
        var trSize = UInt32(MemoryLayout<UInt32>.size)
        var trAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let hasTr = AudioObjectGetPropertyData(devID, &trAddr, 0, nil, &trSize, &transport) == noErr
        let upper = name.uppercased()
        let isMM3A = upper.contains("MM3A") && (!hasTr || transport == kAudioDeviceTransportTypeUSB)
        return (name, isMM3A)
    }
}
