import Foundation
import IOKit.hid

struct MM3APEQBand: Identifiable, Equatable, Sendable {
    let id: Int
    let frequency: Int
    let q: Double
    let gain: Double
    let filterType: UInt8

    var isEnabled: Bool { filterType != 0 }

    var filterTypeName: String {
        switch filterType {
        case 0: return L10n.tr("peq.filter.off")
        case 1: return L10n.tr("peq.filter.low_shelf")
        case 2: return L10n.tr("peq.filter.peaking")
        case 3: return L10n.tr("peq.filter.high_shelf")
        case 4: return L10n.tr("peq.filter.low_pass")
        case 5: return L10n.tr("peq.filter.high_pass")
        default: return L10n.tr("peq.filter.unknown_format", Int(filterType))
        }
    }
}

enum MM3AHIDError: Equatable, Sendable {
    case timeout
    case ioError(IOReturn)

    var localizedDescription: String {
        switch self {
        case .timeout:
            return L10n.tr("hid.error.timeout")
        case .ioError(let code):
            return L10n.tr("hid.error.code_format", Int(code))
        }
    }
}

struct MM3ADeviceSnapshot: Sendable {
    let firmwareVersion: String
    let eqSlot: UInt8
    let preGainDb: Double
    let ledEnabled: Bool
    let lrReversed: Bool?
    let peqBands: [MM3APEQBand]
    let frameModeDescription: String

    var eqSlotName: String {
        Self.eqSlotName(for: eqSlot)
    }

    static func eqSlotName(for slot: UInt8) -> String {
        switch slot {
        case 0: return L10n.tr("eq.slot.0")
        case 1: return L10n.tr("eq.slot.1")
        case 2: return L10n.tr("eq.slot.2")
        case 3: return L10n.tr("eq.slot.3")
        case 63: return L10n.tr("eq.slot.63")
        default: return "\(slot)"
        }
    }

    static func eqSlotShortName(for slot: UInt8) -> String {
        switch slot {
        case 63: return L10n.tr("eq.slot.63_short")
        default: return eqSlotName(for: slot)
        }
    }

    var maxPositiveBandGainDb: Double {
        peqBands.filter(\.isEnabled).map(\.gain).max() ?? 0.0
    }

    var recommendedMaxPreGainDb: Double {
        let peak = max(0.0, maxPositiveBandGainDb)
        guard peak > 0.0 else { return 0.0 }
        let headroom = -ceil(peak * 2.0) / 2.0 - 0.5
        return max(-12.0, min(0.0, headroom))
    }
}

/// Manages USB HID communication with MOONDROP MM3A (`VID 0x35D8`, `PID 0x012E`, Report ID `0x4B`)
/// using Apple's modern single-queue DriverKit API (`IOHIDManagerSetDispatchQueue` / `IOHIDDeviceSetDispatchQueue`).
/// Normal volume updates write `PRE_GAIN` (`0x23`) in RAM only; `OFFSET_SAVE_FLASH` (`0x04`) is only sent on explicit user request.
final class MM3AHIDController: @unchecked Sendable {
    static let vendorID = 0x35D8
    static let productID = 0x012E
    static let reportID: UInt8 = 0x4B
    static let reportSize = 64

    enum Op: UInt8 {
        case write = 0x01
        case read = 0x80
    }

    enum Cmd: UInt8 {
        case offsetSaveFlash = 0x04
        case peqBand = 0x09
        case firmwareVersion = 0x0C
        case eqActive = 0x0F
        case preGain = 0x23
        case led = 0x28
        case lrReverse = 0x30
    }

    var onConnectionChanged: (@Sendable (Bool) -> Void)?
    var onHIDError: (@Sendable (MM3AHIDError?) -> Void)?

    private let hidQueue = DispatchQueue(label: "com.aclgh.MM3AControl.hid", qos: .userInteractive)

    // All mutable HID state below is accessed exclusively on `hidQueue`.
    private var started = false
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var retainedSelfForManager: Unmanaged<MM3AHIDController>?

    // Framing mode: starts with unpadded exact-length frames to avoid macOS SetReport wedging;
    // falls back to 64-byte padded frames automatically if the firmware ignores unpadded reads.
    private var useUnpaddedFrames = true

    // Serialized single-flight mutex + pacing on `hidQueue`
    private var mutexHeld = false
    private var mutexWaiters: [CheckedContinuation<Void, Never>] = []
    private var lastIOCompleteTime = ContinuousClock.now - .milliseconds(250)
    private let minCommandInterval: Duration = .milliseconds(100)

    // In-flight query slot (resumed on `hidQueue`)
    private var pendingQueryCmd: UInt8?
    private var pendingQueryTimeout: DispatchWorkItem?
    private var pendingQueryCont: CheckedContinuation<(reply: [UInt8]?, sendStatus: IOReturn), Never>?

    // Coalesced RAM-only PRE_GAIN write state
    private var pendingPreGainRaw: Int16?
    private var inFlightPreGainRaw: Int16?
    private var lastSentPreGainRaw: Int16?
    private var writeTimerPending = false
    private var coalescedWorkItem: DispatchWorkItem?
    private let coalescedWriteInterval: Duration = .milliseconds(180)

    private var _isConnected = false
    var isConnected: Bool {
        hidQueue.sync { _isConnected }
    }

    func start() {
        hidQueue.async { [weak self] in
            self?.startOnQueue()
        }
    }

    func stop() {
        hidQueue.sync {
            guard started else { return }
            started = false
            failPendingQueryOnQueue()
            coalescedWorkItem?.cancel()
            coalescedWorkItem = nil
            pendingPreGainRaw = nil
            inFlightPreGainRaw = nil
            writeTimerPending = false

            device = nil
            _isConnected = false
            if let mgr = manager {
                manager = nil
                IOHIDManagerCancel(mgr)
            }
        }
    }

    private func startOnQueue() {
        guard !started else { return }
        started = true

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID
        ]
        IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

        let retained = Unmanaged.passRetained(self)
        retainedSelfForManager = retained
        let ctx = retained.toOpaque()

        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { context, _, _, dev in
            guard let context else { return }
            Unmanaged<MM3AHIDController>.fromOpaque(context).takeUnretainedValue().handleDeviceMatchedOnQueue(dev)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { context, _, _, dev in
            guard let context else { return }
            Unmanaged<MM3AHIDController>.fromOpaque(context).takeUnretainedValue().handleDeviceRemovedOnQueue(dev)
        }, ctx)

        IOHIDManagerRegisterInputReportCallback(mgr, { context, _, _, _, _, report, len in
            guard let context, len > 0 else { return }
            let data = Array(UnsafeBufferPointer(start: report, count: len))
            Unmanaged<MM3AHIDController>.fromOpaque(context).takeUnretainedValue().handleInputReportOnQueue(data)
        }, ctx)

        IOHIDManagerSetDispatchQueue(mgr, hidQueue)
        IOHIDManagerSetCancelHandler(mgr) { [weak self] in
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            self?.retainedSelfForManager = nil
            retained.release()
        }

        _ = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(mgr)
        self.manager = mgr
    }

    private func handleDeviceMatchedOnQueue(_ dev: IOHIDDevice) {
        if device === dev { return }

        device = dev
        _isConnected = true
        useUnpaddedFrames = true
        lastSentPreGainRaw = nil
        AppLog.info("MM3A USB HID device connected", category: .hid)
        onConnectionChanged?(true)
    }

    private func handleDeviceRemovedOnQueue(_ dev: IOHIDDevice) {
        guard device === dev else { return }
        device = nil
        _isConnected = false
        lastSentPreGainRaw = nil
        coalescedWorkItem?.cancel()
        coalescedWorkItem = nil
        pendingPreGainRaw = nil
        inFlightPreGainRaw = nil
        writeTimerPending = false
        AppLog.info("MM3A USB HID device disconnected", category: .hid)
        failPendingQueryOnQueue()
        onConnectionChanged?(false)
    }

    private func handleInputReportOnQueue(_ data: [UInt8]) {
        guard data.count >= 4, data[0] == Self.reportID else { return }
        guard let expected = pendingQueryCmd, data[2] == expected else { return }

        pendingQueryTimeout?.cancel()
        pendingQueryTimeout = nil
        pendingQueryCmd = nil
        let cont = pendingQueryCont
        pendingQueryCont = nil
        cont?.resume(returning: (data, kIOReturnSuccess))
    }

    private func failPendingQueryOnQueue() {
        pendingQueryTimeout?.cancel()
        pendingQueryTimeout = nil
        pendingQueryCmd = nil
        let cont = pendingQueryCont
        pendingQueryCont = nil
        cont?.resume(returning: (nil, kIOReturnAborted))
    }

    // MARK: - Serialized Non-Blocking HID Mutex + Pacing

    private func acquire() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            hidQueue.async {
                if self.mutexHeld {
                    self.mutexWaiters.append(cont)
                } else {
                    self.mutexHeld = true
                    let elapsed = ContinuousClock.now - self.lastIOCompleteTime
                    if elapsed >= self.minCommandInterval {
                        cont.resume()
                    } else {
                        let rem = self.minCommandInterval - elapsed
                        let ms = max(1, Int(rem.components.seconds * 1000) + Int(rem.components.attoseconds / 1_000_000_000_000_000))
                        self.hidQueue.asyncAfter(deadline: .now() + .milliseconds(ms)) {
                            cont.resume()
                        }
                    }
                }
            }
        }
    }

    private func release() {
        hidQueue.async {
            self.lastIOCompleteTime = ContinuousClock.now
            if self.mutexWaiters.isEmpty {
                self.mutexHeld = false
            } else {
                let next = self.mutexWaiters.removeFirst()
                self.hidQueue.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    next.resume()
                }
            }
        }
    }

    // MARK: - Low-level Packet Framing

    private func buildPacket(op: Op, cmd: Cmd, payload: [UInt8], unpadded: Bool) -> [UInt8] {
        let len = min(payload.count, Self.reportSize - 4)
        var pkt: [UInt8] = [Self.reportID, op.rawValue, cmd.rawValue, UInt8(len)]
        pkt.append(contentsOf: payload.prefix(len))
        if !unpadded && pkt.count < Self.reportSize {
            pkt.append(contentsOf: repeatElement(0, count: Self.reportSize - pkt.count))
        }
        return pkt
    }

    private func sendReportOnQueue(op: Op, cmd: Cmd, payload: [UInt8], unpadded: Bool) -> IOReturn {
        guard let dev = device else { return kIOReturnNotOpen }
        var pkt = buildPacket(op: op, cmd: cmd, payload: payload, unpadded: unpadded)
        let ret = pkt.withUnsafeMutableBufferPointer { buf -> IOReturn in
            guard let base = buf.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(Self.reportID), base, CFIndex(buf.count))
        }
        if ret == kIOReturnSuccess {
            onHIDError?(nil)
        } else if ret == kIOReturnTimeout {
            AppLog.warning("HID SetReport timeout for cmd=0x\(String(format: "%02X", cmd.rawValue))", category: .hid)
            onHIDError?(.timeout)
        } else {
            AppLog.error("HID SetReport error \(ret) for cmd=0x\(String(format: "%02X", cmd.rawValue))", category: .hid)
            onHIDError?(.ioError(ret))
        }
        return ret
    }

    private func query(cmd: Cmd, payload: [UInt8] = [], timeoutMs: Int = 450, unpaddedOverride: Bool? = nil) async -> (reply: [UInt8]?, sendStatus: IOReturn) {
        await acquire()
        defer { release() }

        return await withCheckedContinuation { cont in
            hidQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: (nil, kIOReturnAborted))
                    return
                }
                let unpadded = unpaddedOverride ?? self.useUnpaddedFrames
                let ret = self.sendReportOnQueue(op: .read, cmd: cmd, payload: payload, unpadded: unpadded)
                guard ret == kIOReturnSuccess else {
                    cont.resume(returning: (nil, ret))
                    return
                }

                self.pendingQueryCmd = cmd.rawValue
                self.pendingQueryCont = cont
                let timeoutWork = DispatchWorkItem { [weak self] in
                    guard let self, self.pendingQueryCmd == cmd.rawValue else { return }
                    self.pendingQueryCmd = nil
                    self.pendingQueryTimeout = nil
                    let c = self.pendingQueryCont
                    self.pendingQueryCont = nil
                    c?.resume(returning: (nil, kIOReturnSuccess))
                }
                self.pendingQueryTimeout = timeoutWork
                self.hidQueue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs), execute: timeoutWork)
            }
        }
    }

    private func write(cmd: Cmd, payload: [UInt8]) async -> Bool {
        await acquire()
        defer { release() }

        return await withCheckedContinuation { cont in
            hidQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: false)
                    return
                }
                let ret = self.sendReportOnQueue(op: .write, cmd: cmd, payload: payload, unpadded: self.useUnpaddedFrames)
                cont.resume(returning: ret == kIOReturnSuccess)
            }
        }
    }

    // MARK: - Public Volume & Device API

    func setPreGainCoalesced(db: Double) {
        let clamped = max(-128.0, min(0.0, db))
        let raw = Int16((clamped * 256.0).rounded())

        hidQueue.async { [weak self] in
            guard let self else { return }
            let latestTarget = self.pendingPreGainRaw ?? self.inFlightPreGainRaw ?? self.lastSentPreGainRaw
            if latestTarget == raw {
                return
            }
            self.pendingPreGainRaw = raw
            if !self.writeTimerPending && self.inFlightPreGainRaw == nil {
                self.scheduleCoalescedTimerOnQueue()
            }
        }
    }

    private func scheduleCoalescedTimerOnQueue() {
        writeTimerPending = true
        let elapsed = ContinuousClock.now - lastIOCompleteTime
        let delayMs: Int
        if elapsed >= coalescedWriteInterval {
            delayMs = 1
        } else {
            let rem = coalescedWriteInterval - elapsed
            delayMs = max(1, Int(rem.components.seconds * 1000) + Int(rem.components.attoseconds / 1_000_000_000_000_000))
        }
        let work = DispatchWorkItem { [weak self] in
            self?.scheduleCoalescedFlush()
        }
        coalescedWorkItem = work
        hidQueue.asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: work)
    }

    private func scheduleCoalescedFlush() {
        writeTimerPending = false
        coalescedWorkItem = nil
        guard inFlightPreGainRaw == nil, let raw = pendingPreGainRaw else { return }
        pendingPreGainRaw = nil
        if lastSentPreGainRaw == raw { return }
        inFlightPreGainRaw = raw

        Task { [weak self] in
            guard let self else { return }
            _ = await self.writePreGainRaw(raw)
            self.finishInFlightCoalescedWrite(raw)
        }
    }

    private func finishInFlightCoalescedWrite(_ raw: Int16) {
        hidQueue.async { [weak self] in
            guard let self else { return }
            if self.inFlightPreGainRaw == raw {
                self.inFlightPreGainRaw = nil
            }
            guard self.started, self._isConnected, let nextRaw = self.pendingPreGainRaw else { return }
            if self.lastSentPreGainRaw == nextRaw {
                self.pendingPreGainRaw = nil
                return
            }
            if !self.writeTimerPending {
                self.scheduleCoalescedTimerOnQueue()
            }
        }
    }

    @discardableResult
    func writePreGainImmediate(db: Double) async -> Bool {
        let clamped = max(-128.0, min(0.0, db))
        let raw = Int16((clamped * 256.0).rounded())
        hidQueue.async { [weak self] in
            guard let self else { return }
            self.coalescedWorkItem?.cancel()
            self.coalescedWorkItem = nil
            self.pendingPreGainRaw = nil
            self.writeTimerPending = false
        }
        return await writePreGainRaw(raw)
    }

    @discardableResult
    private func writePreGainRaw(_ raw: Int16) async -> Bool {
        let u = UInt16(bitPattern: raw)
        let lo = UInt8(u & 0xFF)
        let hi = UInt8((u >> 8) & 0xFF)
        let ok = await write(cmd: .preGain, payload: [lo, hi])
        if ok {
            hidQueue.async { [weak self] in
                self?.lastSentPreGainRaw = raw
            }
        }
        return ok
    }

    func saveOffsetToFlash() async -> Bool {
        let ok = await write(cmd: .offsetSaveFlash, payload: [])
        if ok {
            try? await Task.sleep(for: .milliseconds(220))
        }
        return ok
    }

    func setLED(_ enabled: Bool) async -> Bool {
        await write(cmd: .led, payload: [enabled ? 1 : 0])
    }

    func readLED() async -> Bool? {
        guard let rep = await query(cmd: .led).reply, rep.count > 4 else { return nil }
        return rep[4] != 0
    }

    func setLRReverse(_ enabled: Bool) async -> Bool {
        await write(cmd: .lrReverse, payload: [enabled ? 1 : 0])
    }

    func readLRReverse() async -> Bool? {
        guard let rep = await query(cmd: .lrReverse).reply else { return nil }
        return Self.parseSwitchReply(rep, cmd: .lrReverse)
    }

    /// Mirrors Moondrop Hub's `Gu()` validation: firmware signals support via `rep[3] == 0x01`.
    private static func parseSwitchReply(_ rep: [UInt8], cmd: Cmd) -> Bool? {
        guard rep.count >= 5,
              rep[1] == Op.read.rawValue,
              rep[2] == cmd.rawValue,
              rep[3] == 0x01,
              rep[4] <= 1 else {
            return nil
        }
        return rep[4] == 1
    }

    func readPreGainDb() async -> Double? {
        let res = await query(cmd: .preGain)
        guard let rep = res.reply, rep.count >= 6 else { return nil }
        let raw = Int16(bitPattern: UInt16(rep[4]) | (UInt16(rep[5]) << 8))
        hidQueue.async { [weak self] in
            self?.lastSentPreGainRaw = raw
        }
        return Double(raw) / 256.0
    }

    func readSnapshot() async -> MM3ADeviceSnapshot? {
        guard isConnected else { return nil }

        // Auto-detect framing mode using FIRMWARE_VERSION: try unpadded 4B first;
        // if SetReport succeeded yet device did not reply, fall back to 64B padded frames.
        var fwRes = await query(cmd: .firmwareVersion, timeoutMs: 450, unpaddedOverride: true)
        if fwRes.sendStatus == kIOReturnSuccess, fwRes.reply == nil {
            AppLog.info("Unpadded HID read timed out; falling back to 64B padded frames", category: .hid)
            hidQueue.sync { self.useUnpaddedFrames = false }
            fwRes = await query(cmd: .firmwareVersion, timeoutMs: 450, unpaddedOverride: false)
        } else if fwRes.reply != nil {
            hidQueue.sync { self.useUnpaddedFrames = true }
        }

        guard let fwRep = fwRes.reply, fwRep.count > 4 else { return nil }
        let fwBytes = fwRep.dropFirst(4).prefix { $0 != 0 }
        let fw = String(bytes: fwBytes, encoding: .utf8) ?? L10n.tr("hid.firmware_unknown")

        guard let eqRep = await query(cmd: .eqActive).reply, eqRep.count > 4 else { return nil }
        let eq = eqRep[4]

        guard let pgRep = await query(cmd: .preGain).reply, pgRep.count >= 6 else { return nil }
        let pgRaw = Int16(bitPattern: UInt16(pgRep[4]) | (UInt16(pgRep[5]) << 8))
        let preGain = Double(pgRaw) / 256.0
        hidQueue.async { [weak self] in
            self?.lastSentPreGainRaw = pgRaw
        }

        guard let ledRep = await query(cmd: .led).reply, ledRep.count > 4 else { return nil }
        let led = ledRep[4] != 0

        guard let lrRep = await query(cmd: .lrReverse).reply else { return nil }
        let lr = Self.parseSwitchReply(lrRep, cmd: .lrReverse)

        var bands: [MM3APEQBand] = []
        for idx in 0..<8 {
            guard let bRep = await query(cmd: .peqBand, payload: [0, UInt8(idx)]).reply, bRep.count >= 15 else {
                return nil
            }
            let freq = Int(UInt16(bRep[8]) | (UInt16(bRep[9]) << 8))
            let qRaw = Int16(bitPattern: UInt16(bRep[10]) | (UInt16(bRep[11]) << 8))
            let gRaw = Int16(bitPattern: UInt16(bRep[12]) | (UInt16(bRep[13]) << 8))
            bands.append(MM3APEQBand(
                id: idx,
                frequency: freq,
                q: Double(qRaw) / 256.0,
                gain: Double(gRaw) / 256.0,
                filterType: bRep[14]
            ))
        }

        let modeDesc = hidQueue.sync {
            self.useUnpaddedFrames ? L10n.tr("hid.frame.compact") : L10n.tr("hid.frame.padded")
        }
        AppLog.info("Read snapshot: fw=\(fw), eq=\(eq), preGain=\(String(format: "%.2f", preGain)) dB, padded=\(!useUnpaddedFrames)", category: .hid)
        return MM3ADeviceSnapshot(
            firmwareVersion: fw,
            eqSlot: eq,
            preGainDb: preGain,
            ledEnabled: led,
            lrReversed: lr,
            peqBands: bands,
            frameModeDescription: modeDesc
        )
    }
}
