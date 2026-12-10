import AppKit
import Foundation
import ServiceManagement

enum StartupBehavior: String, CaseIterable, Identifiable {
    case restorePrevious = "restorePrevious"
    case keepHardware = "keepHardware"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restorePrevious: return L10n.tr("startup.restore_previous")
        case .keepHardware: return L10n.tr("startup.keep_hardware")
        }
    }
}

enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    case volumeSpeaker = "volumeSpeaker"
    case mm3aSpeaker = "mm3aSpeaker"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .volumeSpeaker: return L10n.tr("menubar_icon.volume_speaker")
        case .mm3aSpeaker: return L10n.tr("menubar_icon.mm3a_speaker")
        }
    }
}

enum OSDDisplayMode: String, CaseIterable, Identifiable {
    case mouseScreen = "mouseScreen"
    case mainScreen = "mainScreen"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mouseScreen: return L10n.tr("osd_display.mouse_screen")
        case .mainScreen: return L10n.tr("osd_display.main_screen")
        }
    }
}

enum LaunchAtLoginIssue: Equatable {
    case requiresApproval
    case registrationFailed

    var localizedMessage: String {
        switch self {
        case .requiresApproval: return L10n.tr("settings.general.login_error.requires_approval")
        case .registrationFailed: return L10n.tr("settings.general.login_error.failed")
        }
    }
}

@MainActor
final class VolumeController: ObservableObject {
    // Live device & audio state
    @Published private(set) var isConnected = false
    @Published private(set) var firmwareVersion = "--"
    @Published private(set) var eqSlot: UInt8?
    @Published private(set) var frameModeDescription = "--"
    @Published private(set) var peqBands: [MM3APEQBand] = []
    @Published private(set) var recommendedMaxDb: Double = -1.5
    @Published private(set) var defaultOutputRawName: String?
    @Published private(set) var isMM3ADefaultOutput = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var isMediaTapActive = false
    @Published private(set) var hidError: MM3AHIDError?

    var eqSlotName: String {
        eqSlot.map { MM3ADeviceSnapshot.eqSlotName(for: $0) } ?? "--"
    }

    var eqSlotShortName: String {
        eqSlot.map { MM3ADeviceSnapshot.eqSlotShortName(for: $0) } ?? "--"
    }

    var defaultOutputName: String {
        defaultOutputRawName ?? L10n.tr("audio.unknown_device")
    }

    var hidWarning: String? {
        hidError?.localizedDescription
    }

    // Volume state
    @Published var volume: Double = 1.0 // 0.0 ... 1.0
    @Published var isMuted: Bool = false
    @Published private(set) var currentPreGainDb: Double = -1.5

    // Device toggles
    @Published var ledEnabled: Bool = true
    @Published private(set) var supportsLRReverse: Bool = false
    @Published var lrReversed: Bool = false

    // Preferences
    @Published var commitSliderOnRelease: Bool {
        didSet { defaults.set(commitSliderOnRelease, forKey: Keys.commitSliderOnRelease) }
    }
    @Published var smoothTransitions: Bool {
        didSet { defaults.set(smoothTransitions, forKey: Keys.smoothTransitions) }
    }
    @Published var autoHeadroomFromPEQ: Bool {
        didSet {
            defaults.set(autoHeadroomFromPEQ, forKey: Keys.autoHeadroomFromPEQ)
            reapplyEffectiveVolume(smooth: false)
        }
    }
    @Published var manualMaxDb: Double {
        didSet {
            defaults.set(manualMaxDb, forKey: Keys.manualMaxDb)
            if !autoHeadroomFromPEQ {
                reapplyEffectiveVolume(smooth: false)
            }
        }
    }
    @Published var minAudibleDb: Double {
        didSet {
            defaults.set(minAudibleDb, forKey: Keys.minAudibleDb)
            reapplyEffectiveVolume(smooth: false)
        }
    }
    @Published var startupBehavior: StartupBehavior {
        didSet { defaults.set(startupBehavior.rawValue, forKey: Keys.startupBehavior) }
    }
    @Published var interceptMediaKeys: Bool {
        didSet {
            defaults.set(interceptMediaKeys, forKey: Keys.interceptMediaKeys)
            refreshAccessibilityAndTap()
        }
    }
    @Published var onlyInterceptWhenMM3ADefault: Bool {
        didSet { defaults.set(onlyInterceptWhenMM3ADefault, forKey: Keys.onlyInterceptWhenMM3ADefault) }
    }
    @Published var volumeSteps: Int {
        didSet { defaults.set(volumeSteps, forKey: Keys.volumeSteps) }
    }
    @Published var showOSD: Bool {
        didSet { defaults.set(showOSD, forKey: Keys.showOSD) }
    }
    @Published var menuBarIconStyle: MenuBarIconStyle {
        didSet { defaults.set(menuBarIconStyle.rawValue, forKey: Keys.menuBarIconStyle) }
    }
    @Published var appLanguage: AppLanguage {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: Keys.appLanguage)
            L10n.shared.setLanguage(appLanguage)
        }
    }
    @Published var hideMenuBarIcon: Bool {
        didSet { defaults.set(hideMenuBarIcon, forKey: Keys.hideMenuBarIcon) }
    }
    @Published var playVolumeFeedbackSound: Bool {
        didSet { defaults.set(playVolumeFeedbackSound, forKey: Keys.playVolumeFeedbackSound) }
    }
    @Published var osdDisplayMode: OSDDisplayMode {
        didSet { defaults.set(osdDisplayMode.rawValue, forKey: Keys.osdDisplayMode) }
    }
    @Published var useCustomShortcuts: Bool {
        didSet {
            defaults.set(useCustomShortcuts, forKey: Keys.useCustomShortcuts)
            syncHotKeys()
        }
    }
    @Published var customVolumeUpShortcut: HotKeyBinding? {
        didSet {
            saveShortcut(customVolumeUpShortcut, forKey: Keys.customVolumeUpShortcut)
            syncHotKeys()
        }
    }
    @Published var customVolumeDownShortcut: HotKeyBinding? {
        didSet {
            saveShortcut(customVolumeDownShortcut, forKey: Keys.customVolumeDownShortcut)
            syncHotKeys()
        }
    }
    @Published var customMuteShortcut: HotKeyBinding? {
        didSet {
            saveShortcut(customMuteShortcut, forKey: Keys.customMuteShortcut)
            syncHotKeys()
        }
    }
    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }
    @Published var launchAtLogin: Bool = false
    @Published private(set) var launchAtLoginIssue: LaunchAtLoginIssue?

    var onShowOSD: ((Double, Bool, Double, Int, OSDDisplayMode) -> Void)?

    private enum Keys {
        static let commitSliderOnRelease = "commitSliderOnRelease"
        static let smoothTransitions = "smoothTransitions"
        static let autoHeadroomFromPEQ = "autoHeadroomFromPEQ"
        static let manualMaxDb = "manualMaxDb"
        static let minAudibleDb = "minAudibleDb"
        static let startupBehavior = "startupBehavior"
        static let interceptMediaKeys = "interceptMediaKeys"
        static let onlyInterceptWhenMM3ADefault = "onlyInterceptWhenMM3ADefault"
        static let volumeSteps = "volumeSteps"
        static let showOSD = "showOSD"
        static let menuBarIconStyle = "menuBarIconStyle"
        static let appLanguage = "appLanguage"
        static let hideMenuBarIcon = "hideMenuBarIcon"
        static let playVolumeFeedbackSound = "playVolumeFeedbackSound"
        static let osdDisplayMode = "osdDisplayMode"
        static let useCustomShortcuts = "useCustomShortcuts"
        static let customVolumeUpShortcut = "customVolumeUpShortcut"
        static let customVolumeDownShortcut = "customVolumeDownShortcut"
        static let customMuteShortcut = "customMuteShortcut"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let savedVolume = "savedVolume"
        static let savedMuted = "savedMuted"
    }

    private let defaults = UserDefaults.standard
    private let hid = MM3AHIDController()
    private let audioMonitor = AudioOutputMonitor()
    private let mediaKeys = MediaKeyInterceptor()
    private let hotKeys = HotKeyManager()
    private lazy var volumeFeedbackSound: NSSound? = {
        let bezelPath = "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff"
        if FileManager.default.fileExists(atPath: bezelPath),
           let sound = NSSound(contentsOfFile: bezelPath, byReference: true) {
            return sound
        }
        return NSSound(named: NSSound.Name("Pop"))
    }()

    private var rampTask: Task<Void, Never>?
    private var axPollTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var isBootstrapping = false
    private var lastHardwarePreGainDb: Double = -1.5

    var effectiveMaxDb: Double {
        autoHeadroomFromPEQ ? recommendedMaxDb : manualMaxDb
    }

    var effectiveVolume: Double {
        isMuted ? 0.0 : volume
    }

    var volumePercentage: Int {
        Int((effectiveVolume * 100.0).rounded())
    }

    init() {
        defaults.register(defaults: [
            Keys.commitSliderOnRelease: true,
            Keys.smoothTransitions: false,
            Keys.autoHeadroomFromPEQ: true,
            Keys.manualMaxDb: -1.5,
            Keys.minAudibleDb: -45.0,
            Keys.startupBehavior: StartupBehavior.restorePrevious.rawValue,
            Keys.interceptMediaKeys: true,
            Keys.onlyInterceptWhenMM3ADefault: true,
            Keys.volumeSteps: 16,
            Keys.showOSD: true,
            Keys.menuBarIconStyle: MenuBarIconStyle.volumeSpeaker.rawValue,
            Keys.appLanguage: AppLanguage.system.rawValue,
            Keys.hideMenuBarIcon: false,
            Keys.playVolumeFeedbackSound: false,
            Keys.osdDisplayMode: OSDDisplayMode.mouseScreen.rawValue,
            Keys.useCustomShortcuts: false,
            Keys.hasCompletedOnboarding: false,
            Keys.savedMuted: false
        ])

        self.commitSliderOnRelease = defaults.bool(forKey: Keys.commitSliderOnRelease)
        self.smoothTransitions = defaults.bool(forKey: Keys.smoothTransitions)
        self.autoHeadroomFromPEQ = defaults.bool(forKey: Keys.autoHeadroomFromPEQ)
        self.manualMaxDb = defaults.double(forKey: Keys.manualMaxDb)
        self.minAudibleDb = defaults.double(forKey: Keys.minAudibleDb)
        self.startupBehavior = StartupBehavior(rawValue: defaults.string(forKey: Keys.startupBehavior) ?? "") ?? .restorePrevious
        self.interceptMediaKeys = defaults.bool(forKey: Keys.interceptMediaKeys)
        self.onlyInterceptWhenMM3ADefault = defaults.bool(forKey: Keys.onlyInterceptWhenMM3ADefault)
        self.volumeSteps = max(8, defaults.integer(forKey: Keys.volumeSteps))
        self.showOSD = defaults.bool(forKey: Keys.showOSD)
        self.menuBarIconStyle = MenuBarIconStyle(rawValue: defaults.string(forKey: Keys.menuBarIconStyle) ?? "") ?? .volumeSpeaker
        let initialLanguage = AppLanguage(rawValue: defaults.string(forKey: Keys.appLanguage) ?? "") ?? .system
        self.appLanguage = initialLanguage
        L10n.shared.setLanguage(initialLanguage)
        self.hideMenuBarIcon = defaults.bool(forKey: Keys.hideMenuBarIcon)
        self.playVolumeFeedbackSound = defaults.bool(forKey: Keys.playVolumeFeedbackSound)
        self.osdDisplayMode = OSDDisplayMode(rawValue: defaults.string(forKey: Keys.osdDisplayMode) ?? "") ?? .mouseScreen
        self.useCustomShortcuts = defaults.bool(forKey: Keys.useCustomShortcuts)
        self.customVolumeUpShortcut = Self.loadShortcut(from: defaults, forKey: Keys.customVolumeUpShortcut)
        self.customVolumeDownShortcut = Self.loadShortcut(from: defaults, forKey: Keys.customVolumeDownShortcut)
        self.customMuteShortcut = Self.loadShortcut(from: defaults, forKey: Keys.customMuteShortcut)
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.isMuted = defaults.bool(forKey: Keys.savedMuted)
        if defaults.object(forKey: Keys.savedVolume) != nil {
            self.volume = max(0.0, min(1.0, defaults.double(forKey: Keys.savedVolume)))
        }
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)

        wireCallbacks()
    }

    func start() {
        AppLog.info("VolumeController starting", category: .app)
        hid.start()
        audioMonitor.start()
        refreshAccessibilityAndTap()
        syncHotKeys()

        axPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.interceptMediaKeys {
                    if !self.isMediaTapActive {
                        self.refreshAccessibilityAndTap()
                    } else if self.accessibilityGranted {
                        self.isMediaTapActive = self.mediaKeys.ensureEnabled()
                    }
                }
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                AppLog.info("System didWake notification received", category: .app)
                if self.interceptMediaKeys && self.accessibilityGranted {
                    self.isMediaTapActive = self.mediaKeys.ensureEnabled()
                }
                guard self.isConnected else { return }
                try? await Task.sleep(for: .seconds(1))
                if self.isConnected {
                    await self.syncOnConnect()
                }
            }
        }
    }

    func stop() {
        AppLog.info("VolumeController stopping", category: .app)
        axPollTimer?.invalidate()
        axPollTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        rampTask?.cancel()
        hotKeys.stop()
        mediaKeys.stop()
        audioMonitor.stop()
        hid.stop()
    }

    private func wireCallbacks() {
        hid.onConnectionChanged = { [weak self] connected in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isConnected = connected
                if connected {
                    self.hidError = nil
                    await self.syncOnConnect()
                } else {
                    self.rampTask?.cancel()
                    self.rampTask = nil
                    self.firmwareVersion = "--"
                    self.eqSlot = nil
                    self.frameModeDescription = "--"
                    self.peqBands = []
                    self.supportsLRReverse = false
                    self.lrReversed = false
                    self.hidError = nil
                }
            }
        }

        hid.onHIDError = { [weak self] error in
            Task { @MainActor [weak self] in
                self?.hidError = error
            }
        }

        audioMonitor.onDefaultOutputChanged = { [weak self] name, isMM3A in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.defaultOutputRawName = name
                self.isMM3ADefaultOutput = isMM3A
            }
        }

        mediaKeys.shouldIntercept = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return false }
                guard self.interceptMediaKeys, self.isConnected else { return false }
                if self.onlyInterceptWhenMM3ADefault {
                    return self.isMM3ADefaultOutput
                }
                return true
            }
        }

        mediaKeys.onKeyAction = { [weak self] action in
            Task { @MainActor [weak self] in
                self?.handleMediaKeyAction(action)
            }
        }

        hotKeys.onAction = { [weak self] action in
            guard let self, self.isConnected else { return }
            switch action {
            case .volumeUp:
                self.stepVolume(deltaSteps: 1.0, showHUD: true)
            case .volumeDown:
                self.stepVolume(deltaSteps: -1.0, showHUD: true)
            case .muteToggle:
                self.toggleMute(showHUD: true)
            }
        }
    }

    private func syncOnConnect() async {
        try? await Task.sleep(for: .milliseconds(200))
        guard let snap = await hid.readSnapshot() else { return }

        isBootstrapping = true
        defer { isBootstrapping = false }

        applySnapshotMetadata(snap)

        let hasSavedVolume = (defaults.object(forKey: Keys.savedVolume) != nil)
        if startupBehavior == .restorePrevious, hasSavedVolume {
            let savedV = max(0.0, min(1.0, defaults.double(forKey: Keys.savedVolume)))
            let savedM = defaults.bool(forKey: Keys.savedMuted)
            self.volume = savedV
            self.isMuted = savedM
            let targetDb = quantizedDb(dbForVolume(savedV, muted: savedM))
            self.currentPreGainDb = targetDb
            self.lastHardwarePreGainDb = targetDb
            hid.setPreGainCoalesced(db: targetDb)
        } else {
            let mapped = volumeFromHardwareDb(snap.preGainDb)
            self.volume = mapped.volume
            self.isMuted = mapped.muted
            self.currentPreGainDb = snap.preGainDb
            self.lastHardwarePreGainDb = snap.preGainDb
            persistVolume()
        }
    }

    func refreshDeviceInfo() async {
        guard let snap = await hid.readSnapshot() else {
            isConnected = hid.isConnected
            return
        }
        isConnected = true
        applySnapshotMetadata(snap)
        let mapped = volumeFromHardwareDb(snap.preGainDb)
        self.volume = mapped.volume
        self.isMuted = mapped.muted
        self.currentPreGainDb = snap.preGainDb
        self.lastHardwarePreGainDb = snap.preGainDb
        persistVolume()
    }

    private func applySnapshotMetadata(_ snap: MM3ADeviceSnapshot) {
        self.firmwareVersion = snap.firmwareVersion
        self.eqSlot = snap.eqSlot
        self.frameModeDescription = snap.frameModeDescription
        self.peqBands = snap.peqBands
        self.recommendedMaxDb = snap.recommendedMaxPreGainDb
        self.ledEnabled = snap.ledEnabled
        self.supportsLRReverse = (snap.lrReversed != nil)
        self.lrReversed = snap.lrReversed ?? false
    }

    // MARK: - Volume Controls

    /// Updates slider UI and dB preview smoothly at 60fps without sending USB HID traffic.
    func previewVolume(_ newVolume: Double) {
        let clamped = max(0.0, min(1.0, newVolume))
        let newMuted = (clamped <= 0.0001)
        self.volume = clamped
        self.isMuted = newMuted
        self.currentPreGainDb = quantizedDb(dbForVolume(clamped, muted: newMuted), stepDb: commitSliderOnRelease ? 0.1 : 0.5)
    }

    /// Commits volume to the speaker via RAM-only `PRE_GAIN`.
    func commitVolume(_ newVolume: Double, smooth: Bool = false, showHUD: Bool = false) {
        let clamped = max(0.0, min(1.0, newVolume))
        let newMuted = (clamped <= 0.0001)
        self.volume = clamped
        self.isMuted = newMuted
        persistVolume()

        let stepDb = (!smooth && !commitSliderOnRelease) ? 0.5 : 0.1
        let targetDb = quantizedDb(dbForVolume(clamped, muted: newMuted), stepDb: stepDb)
        applyHardwarePreGain(to: targetDb, smooth: smooth)

        if showHUD && showOSD {
            onShowOSD?(effectiveVolume, isMuted, targetDb, volumeSteps, osdDisplayMode)
        }
    }

    func toggleMute(showHUD: Bool = true) {
        if isMuted {
            if volume <= 0.01 {
                volume = 1.0 / Double(volumeSteps)
            }
            isMuted = false
        } else {
            isMuted = true
        }
        persistVolume()

        let targetDb = quantizedDb(dbForVolume(volume, muted: isMuted))
        applyHardwarePreGain(to: targetDb, smooth: smoothTransitions)

        if showHUD && showOSD {
            onShowOSD?(effectiveVolume, isMuted, targetDb, volumeSteps, osdDisplayMode)
        }
    }

    func stepVolume(deltaSteps: Double, showHUD: Bool = true) {
        let stepSize = 1.0 / Double(max(8, volumeSteps))
        let base = isMuted ? 0.0 : volume
        let next = max(0.0, min(1.0, base + deltaSteps * stepSize))

        if next <= 0.0001 {
            volume = 0.0
            isMuted = true
        } else {
            volume = next
            isMuted = false
        }
        persistVolume()

        let targetDb = quantizedDb(dbForVolume(volume, muted: isMuted))
        applyHardwarePreGain(to: targetDb, smooth: smoothTransitions)

        if showHUD && playVolumeFeedbackSound && !isMuted && effectiveVolume > 0.0001 {
            playFeedbackSound()
        }

        if showHUD && showOSD {
            onShowOSD?(effectiveVolume, isMuted, targetDb, volumeSteps, osdDisplayMode)
        }
    }

    private func playFeedbackSound() {
        guard let sound = volumeFeedbackSound else { return }
        sound.stop()
        sound.play()
    }

    private func handleMediaKeyAction(_ action: MediaKeyInterceptor.KeyAction) {
        switch action {
        case .volumeUp(let fine):
            stepVolume(deltaSteps: fine ? 0.25 : 1.0, showHUD: true)
        case .volumeDown(let fine):
            stepVolume(deltaSteps: fine ? -0.25 : -1.0, showHUD: true)
        case .muteToggle:
            toggleMute(showHUD: true)
        }
    }

    private func reapplyEffectiveVolume(smooth: Bool) {
        guard !isBootstrapping, isConnected else { return }
        let targetDb = quantizedDb(dbForVolume(volume, muted: isMuted))
        applyHardwarePreGain(to: targetDb, smooth: smooth)
    }

    private func applyHardwarePreGain(to targetDb: Double, smooth: Bool) {
        rampTask?.cancel()

        guard isConnected else {
            currentPreGainDb = targetDb
            lastHardwarePreGainDb = targetDb
            return
        }

        let startDb = lastHardwarePreGainDb
        // Ramp smoothly across large jumps (>= 4 dB) when enabled, using true hardware start dB.
        if !smooth || !smoothTransitions || abs(targetDb - startDb) < 4.0 {
            currentPreGainDb = targetDb
            lastHardwarePreGainDb = targetDb
            hid.setPreGainCoalesced(db: targetDb)
            return
        }

        let effectiveStart = (startDb < minAudibleDb - 5.0) ? minAudibleDb : startDb
        let effectiveEnd = (targetDb < minAudibleDb - 5.0) ? minAudibleDb : targetDb

        rampTask = Task { [weak self] in
            guard let self else { return }
            let steps = 4
            for i in 1...steps {
                if Task.isCancelled { return }
                let t = Double(i) / Double(steps)
                let db = (i == steps) ? targetDb : self.quantizedDb(effectiveStart + (effectiveEnd - effectiveStart) * t, stepDb: 0.1)
                self.currentPreGainDb = db
                self.lastHardwarePreGainDb = db
                _ = await self.hid.writePreGainImmediate(db: db)
                if i < steps {
                    try? await Task.sleep(for: .milliseconds(110))
                }
            }
        }
    }

    func quantizedDb(_ db: Double, stepDb: Double = 0.1) -> Double {
        if db <= -127.5 {
            return -128.0
        }
        let maxDb = effectiveMaxDb
        let clamped = max(minAudibleDb, min(maxDb, db))
        let scale = 1.0 / stepDb
        return (clamped * scale).rounded() / scale
    }

    func dbForVolume(_ v: Double, muted: Bool) -> Double {
        if muted || v <= 0.0001 {
            return -128.0
        }
        let maxDb = effectiveMaxDb
        let minDb = min(minAudibleDb, maxDb - 1.0)
        return minDb + v * (maxDb - minDb)
    }

    private func volumeFromHardwareDb(_ db: Double) -> (volume: Double, muted: Bool) {
        let maxDb = effectiveMaxDb
        let minDb = min(minAudibleDb, maxDb - 1.0)
        if db <= minDb - 5.0 {
            return (0.0, true)
        }
        let normalized = (db - minDb) / max(0.1, maxDb - minDb)
        return (max(0.0, min(1.0, normalized)), false)
    }

    private func persistVolume() {
        defaults.set(volume, forKey: Keys.savedVolume)
        defaults.set(isMuted, forKey: Keys.savedMuted)
    }

    // MARK: - Device Features

    func saveCurrentVolumeToFlash() async -> Bool {
        guard isConnected, !isMuted, effectiveVolume > 0.0001 else { return false }
        let targetDb = quantizedDb(dbForVolume(volume, muted: isMuted))
        currentPreGainDb = targetDb
        lastHardwarePreGainDb = targetDb
        guard await hid.writePreGainImmediate(db: targetDb) else {
            return false
        }
        return await hid.saveOffsetToFlash()
    }

    func updateLED(_ enabled: Bool) {
        ledEnabled = enabled
        Task {
            _ = await hid.setLED(enabled)
            try? await Task.sleep(for: .milliseconds(120))
            if let actual = await hid.readLED() {
                self.ledEnabled = actual
            }
        }
    }

    func updateLRReverse(_ enabled: Bool) {
        lrReversed = enabled
        Task {
            _ = await hid.setLRReverse(enabled)
            try? await Task.sleep(for: .milliseconds(120))
            if let actual = await hid.readLRReverse() {
                self.lrReversed = actual
            }
        }
    }

    // MARK: - System & Permissions

    func refreshAccessibilityAndTap() {
        accessibilityGranted = MediaKeyInterceptor.isAccessibilityTrusted(prompt: false)
        if interceptMediaKeys && accessibilityGranted {
            isMediaTapActive = mediaKeys.start()
        } else {
            mediaKeys.stop()
            isMediaTapActive = false
        }
    }

    func requestAccessibilityPermission() {
        _ = MediaKeyInterceptor.isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshAccessibilityAndTap()
    }

    func setHotKeysSuspended(_ suspended: Bool) {
        hotKeys.setSuspended(suspended)
    }

    private func syncHotKeys() {
        guard useCustomShortcuts else {
            hotKeys.stop()
            return
        }
        var bindings: [HotKeyAction: HotKeyBinding] = [:]
        if let customVolumeUpShortcut { bindings[.volumeUp] = customVolumeUpShortcut }
        if let customVolumeDownShortcut { bindings[.volumeDown] = customVolumeDownShortcut }
        if let customMuteShortcut { bindings[.muteToggle] = customMuteShortcut }
        hotKeys.update(bindings: bindings)
    }

    private func saveShortcut(_ binding: HotKeyBinding?, forKey key: String) {
        if let binding, let data = try? JSONEncoder().encode(binding) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func loadShortcut(from defaults: UserDefaults, forKey key: String) -> HotKeyBinding? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeyBinding.self, from: data)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginIssue = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let status = SMAppService.mainApp.status
            launchAtLogin = (status == .enabled)
            if enabled && status == .requiresApproval {
                launchAtLoginIssue = .requiresApproval
                AppLog.warning("Launch at login requires user approval in System Settings", category: .app)
            } else if enabled && status != .enabled {
                launchAtLoginIssue = .registrationFailed
                AppLog.warning("Launch at login unexpected status: \(status.rawValue)", category: .app)
            }
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            if enabled {
                launchAtLoginIssue = .registrationFailed
            }
            AppLog.error("SMAppService setLaunchAtLogin(\(enabled)) failed: \(error.localizedDescription)", category: .app)
        }
    }

    func resetSettings() {
        for key in [
            Keys.commitSliderOnRelease, Keys.smoothTransitions, Keys.autoHeadroomFromPEQ,
            Keys.manualMaxDb, Keys.minAudibleDb, Keys.startupBehavior,
            Keys.interceptMediaKeys, Keys.onlyInterceptWhenMM3ADefault,
            Keys.volumeSteps, Keys.showOSD, Keys.menuBarIconStyle, Keys.appLanguage,
            Keys.hideMenuBarIcon, Keys.playVolumeFeedbackSound, Keys.osdDisplayMode,
            Keys.useCustomShortcuts, Keys.customVolumeUpShortcut,
            Keys.customVolumeDownShortcut, Keys.customMuteShortcut
        ] {
            defaults.removeObject(forKey: key)
        }
        commitSliderOnRelease = true
        smoothTransitions = false
        autoHeadroomFromPEQ = true
        manualMaxDb = -1.5
        minAudibleDb = -45.0
        startupBehavior = .restorePrevious
        interceptMediaKeys = true
        onlyInterceptWhenMM3ADefault = true
        volumeSteps = 16
        showOSD = true
        menuBarIconStyle = .volumeSpeaker
        appLanguage = .system
        hideMenuBarIcon = false
        playVolumeFeedbackSound = false
        osdDisplayMode = .mouseScreen
        useCustomShortcuts = false
        customVolumeUpShortcut = nil
        customVolumeDownShortcut = nil
        customMuteShortcut = nil
        refreshAccessibilityAndTap()
        syncHotKeys()
        AppLog.info("Settings reset to defaults", category: .app)
    }

    func buildDiagnosticsReport() -> String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let peqLines = peqBands.map { b in
            String(format: "  Band %d: %@  %5d Hz  Q=%.2f  gain=%+.2f dB", b.id + 1, b.filterTypeName, b.frequency, b.q, b.gain)
        }.joined(separator: "\n")

        return """
        MM3A Control Diagnostics
        Generated: \(ISO8601DateFormatter().string(from: Date()))
        App Version: \(short) (\(build))
        Bundle Path: \(Bundle.main.bundlePath)
        macOS: \(osVersion)

        Device State:
          HID Connected: \(isConnected)
          Framing Mode: \(frameModeDescription)
          Firmware: \(firmwareVersion)
          EQ Slot: \(eqSlotName)
          Current PRE_GAIN: \(String(format: "%.2f dB", currentPreGainDb))
          Effective Max dB: \(String(format: "%.1f dB", effectiveMaxDb)) (autoHeadroom=\(autoHeadroomFromPEQ))
          Muted: \(isMuted), Volume: \(volumePercentage)%
          LED Enabled: \(ledEnabled), L/R Supported: \(supportsLRReverse), L/R Reversed: \(lrReversed)
          Default Audio Output: \(defaultOutputName) (isMM3A=\(isMM3ADefaultOutput))

        Input & Permissions:
          Accessibility Granted: \(accessibilityGranted)
          Media Key Tap Active: \(isMediaTapActive)
          Intercept Media Keys: \(interceptMediaKeys) (onlyWhenMM3ADefault=\(onlyInterceptWhenMM3ADefault))
          Custom Shortcuts: \(useCustomShortcuts) (up=\(customVolumeUpShortcut?.displayString ?? "none"), down=\(customVolumeDownShortcut?.displayString ?? "none"), mute=\(customMuteShortcut?.displayString ?? "none"))
          Hide Menu Bar Icon: \(hideMenuBarIcon)
          OSD Display Mode: \(osdDisplayMode.rawValue)

        PEQ Bands (\(peqBands.count)):
        \(peqLines.isEmpty ? "  (none)" : peqLines)

        Recent Logs:
        \(AppLog.recentLogsText())
        """
    }
}
