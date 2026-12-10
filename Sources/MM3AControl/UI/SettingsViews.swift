import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case keyboard
    case device
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L10n.tr("settings.tab.general")
        case .keyboard: return L10n.tr("settings.tab.keyboard")
        case .device: return L10n.tr("settings.tab.device")
        case .about: return L10n.tr("settings.tab.about")
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "switch.2"
        case .keyboard: return "keyboard"
        case .device: return "hifispeaker.2"
        case .about: return "info.circle"
        }
    }

    var toolbarIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("tab.\(rawValue)")
    }
}

private struct PrefRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .frame(width: 148, alignment: .trailing)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct PrefHint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 18)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var controller: VolumeController
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = l10n.revision
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                PrefRow(label: L10n.tr("settings.general.section.general")) {
                    Toggle(L10n.tr("settings.general.commit_on_release"), isOn: $controller.commitSliderOnRelease)
                        .toggleStyle(.checkbox)
                    PrefHint(L10n.tr("settings.general.commit_on_release_hint"))

                    Toggle(L10n.tr("settings.general.smooth_transitions"), isOn: $controller.smoothTransitions)
                        .toggleStyle(.checkbox)
                        .padding(.top, 4)
                    PrefHint(L10n.tr("settings.general.smooth_transitions_hint"))

                    Toggle(L10n.tr("settings.general.auto_headroom"), isOn: $controller.autoHeadroomFromPEQ)
                        .toggleStyle(.checkbox)
                        .padding(.top, 4)
                    PrefHint(L10n.tr("settings.general.auto_headroom_hint", controller.recommendedMaxDb))

                    if !controller.autoHeadroomFromPEQ {
                        HStack(spacing: 10) {
                            Text(L10n.tr("settings.general.max_gain"))
                                .font(.system(size: 12))
                            Slider(value: $controller.manualMaxDb, in: -12.0...0.0, step: 0.5)
                                .frame(width: 170)
                            Text(String(format: "%.1f dB", controller.manualMaxDb))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 18)
                        .padding(.top, 2)
                    }
                }

                PrefRow(label: L10n.tr("settings.general.volume_range")) {
                    Picker("", selection: $controller.minAudibleDb) {
                        Text("-36 dB").tag(-36.0)
                        Text(L10n.tr("settings.general.volume_range_default")).tag(-45.0)
                        Text("-60 dB").tag(-60.0)
                    }
                    .labelsHidden()
                    .frame(width: 280)

                    Text(L10n.tr("settings.general.volume_range_hint"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            PrefRow(label: L10n.tr("settings.general.section.startup")) {
                Picker("", selection: $controller.startupBehavior) {
                    ForEach(StartupBehavior.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 280)

                Text(L10n.tr("settings.general.startup_hint"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                PrefRow(label: L10n.tr("settings.general.language")) {
                    Picker("", selection: $controller.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 280)
                }

                PrefRow(label: L10n.tr("settings.general.menubar_icon")) {
                    Picker("", selection: $controller.menuBarIconStyle) {
                        ForEach(MenuBarIconStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 280)
                    .disabled(controller.hideMenuBarIcon)
                }

                PrefRow(label: L10n.tr("settings.general.section.application")) {
                    Toggle(L10n.tr("settings.general.hide_menubar_icon"), isOn: $controller.hideMenuBarIcon)
                        .toggleStyle(.checkbox)
                    PrefHint(L10n.tr("settings.general.hide_menubar_icon_hint"))

                    Toggle(L10n.tr("settings.general.launch_at_login"), isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .padding(.top, 2)

                    if let issue = controller.launchAtLoginIssue {
                        Text(issue.localizedMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 18)
                    }

                    Button(L10n.tr("settings.general.reset_button")) {
                        confirmResetSettings()
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .animation(.easeInOut(duration: 0.22), value: l10n.revision)
        .animation(.easeInOut(duration: 0.22), value: controller.autoHeadroomFromPEQ)
        .animation(.easeInOut(duration: 0.22), value: controller.launchAtLoginIssue)
    }

    private func confirmResetSettings() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("settings.general.reset_alert.title")
        alert.informativeText = L10n.tr("settings.general.reset_alert.message")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.tr("settings.general.reset_alert.confirm"))
        alert.addButton(withTitle: L10n.tr("settings.general.reset_alert.cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            controller.resetSettings()
        }
    }
}

@MainActor
final class ShortcutRecordingCoordinator: ObservableObject {
    private weak var controller: VolumeController?
    @Published private(set) var activeAction: HotKeyAction?
    private var keyMonitor: Any?

    init(controller: VolumeController) {
        self.controller = controller
    }

    func toggleRecording(for action: HotKeyAction) {
        if activeAction == action {
            stopRecording()
        } else {
            startRecording(for: action)
        }
    }

    func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if activeAction != nil {
            activeAction = nil
            controller?.setHotKeysSuspended(false)
        }
    }

    private func startRecording(for action: HotKeyAction) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        activeAction = action
        controller?.setHotKeysSuspended(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc cancels
                self.stopRecording()
                return nil
            }
            if event.keyCode == 51 || event.keyCode == 117 { // Delete clears
                self.setBinding(nil, for: action)
                self.stopRecording()
                return nil
            }
            if let captured = HotKeyBinding.from(event: event) {
                self.setBinding(captured, for: action)
                self.stopRecording()
                return nil
            }
            return nil
        }
    }

    private func setBinding(_ binding: HotKeyBinding?, for action: HotKeyAction) {
        switch action {
        case .volumeUp:
            controller?.customVolumeUpShortcut = binding
        case .volumeDown:
            controller?.customVolumeDownShortcut = binding
        case .muteToggle:
            controller?.customMuteShortcut = binding
        }
    }
}

struct KeyboardSettingsView: View {
    @ObservedObject var controller: VolumeController
    @ObservedObject var recorder: ShortcutRecordingCoordinator
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = l10n.revision
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                PrefRow(label: L10n.tr("settings.keyboard.section.volume_control")) {
                    Toggle(L10n.tr("settings.keyboard.intercept_media_keys"), isOn: $controller.interceptMediaKeys)
                        .toggleStyle(.checkbox)
                    PrefHint(L10n.tr("settings.keyboard.intercept_media_keys_hint"))

                    Toggle(L10n.tr("settings.keyboard.only_when_mm3a_default"), isOn: $controller.onlyInterceptWhenMM3ADefault)
                        .toggleStyle(.checkbox)
                        .disabled(!controller.interceptMediaKeys)
                        .padding(.top, 4)
                    PrefHint(L10n.tr("settings.keyboard.only_when_mm3a_default_hint"))

                    Toggle(L10n.tr("settings.keyboard.show_osd"), isOn: $controller.showOSD)
                        .toggleStyle(.checkbox)
                        .padding(.top, 4)

                    Toggle(L10n.tr("settings.keyboard.play_feedback_sound"), isOn: $controller.playVolumeFeedbackSound)
                        .toggleStyle(.checkbox)
                        .padding(.top, 2)
                }

                PrefRow(label: L10n.tr("settings.keyboard.osd_steps")) {
                    Picker("", selection: $controller.volumeSteps) {
                        Text(L10n.tr("settings.keyboard.osd_steps_default")).tag(16)
                        Text(L10n.tr("settings.keyboard.osd_steps_format", 20)).tag(20)
                        Text(L10n.tr("settings.keyboard.osd_steps_format", 32)).tag(32)
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .disabled(!controller.showOSD)
                }

                PrefRow(label: L10n.tr("settings.keyboard.osd_display")) {
                    Picker("", selection: $controller.osdDisplayMode) {
                        ForEach(OSDDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .disabled(!controller.showOSD)
                }
            }

            Divider()

            PrefRow(label: L10n.tr("settings.keyboard.section.custom_shortcuts")) {
                Toggle(L10n.tr("settings.keyboard.enable_custom_shortcuts"), isOn: $controller.useCustomShortcuts)
                    .toggleStyle(.checkbox)
                PrefHint(L10n.tr("settings.keyboard.custom_shortcuts_hint"))

                if controller.useCustomShortcuts {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Text(L10n.tr("settings.keyboard.shortcut.volume_up"))
                                .font(.system(size: 12))
                                .gridColumnAlignment(.trailing)
                            ShortcutRecorderControl(
                                action: .volumeUp,
                                binding: $controller.customVolumeUpShortcut,
                                recorder: recorder
                            )
                        }
                        GridRow {
                            Text(L10n.tr("settings.keyboard.shortcut.volume_down"))
                                .font(.system(size: 12))
                                .gridColumnAlignment(.trailing)
                            ShortcutRecorderControl(
                                action: .volumeDown,
                                binding: $controller.customVolumeDownShortcut,
                                recorder: recorder
                            )
                        }
                        GridRow {
                            Text(L10n.tr("settings.keyboard.shortcut.mute_toggle"))
                                .font(.system(size: 12))
                                .gridColumnAlignment(.trailing)
                            ShortcutRecorderControl(
                                action: .muteToggle,
                                binding: $controller.customMuteShortcut,
                                recorder: recorder
                            )
                        }
                    }
                    .padding(.leading, 18)
                    .padding(.top, 4)
                }
            }

            Divider()

            PrefRow(label: L10n.tr("settings.keyboard.section.permissions")) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.accessibilityGranted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(controller.accessibilityGranted ? L10n.tr("settings.keyboard.accessibility_granted") : L10n.tr("settings.keyboard.accessibility_denied"))
                        .font(.system(size: 12.5))
                }

                HStack(spacing: 10) {
                    Button(L10n.tr("settings.keyboard.open_system_settings")) {
                        controller.requestAccessibilityPermission()
                    }
                    Button(L10n.tr("settings.keyboard.recheck")) {
                        controller.refreshAccessibilityAndTap()
                    }
                }
                .padding(.top, 2)

                Text(L10n.tr("settings.keyboard.accessibility_hint"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .animation(.easeInOut(duration: 0.22), value: l10n.revision)
        .animation(.easeInOut(duration: 0.22), value: controller.useCustomShortcuts)
    }
}

private struct ShortcutRecorderControl: View {
    let action: HotKeyAction
    @Binding var binding: HotKeyBinding?
    @ObservedObject var recorder: ShortcutRecordingCoordinator
    @ObservedObject private var l10n = L10n.shared

    private var isRecording: Bool {
        recorder.activeAction == action
    }

    var body: some View {
        let _ = l10n.revision
        HStack(spacing: 8) {
            Button {
                recorder.toggleRecording(for: action)
            } label: {
                Text(buttonText)
                    .font(.system(size: 11.5, design: isRecording ? .default : .monospaced))
                    .foregroundStyle(isRecording ? Color.accentColor : (binding == nil ? .secondary : .primary))
                    .frame(width: 136, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isRecording ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            if binding != nil && !isRecording {
                Button {
                    binding = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("settings.keyboard.shortcut.clear"))
            }
        }
    }

    private var buttonText: String {
        if isRecording {
            return L10n.tr("settings.keyboard.shortcut.recording")
        }
        return binding?.displayString ?? L10n.tr("settings.keyboard.shortcut.record")
    }
}

struct DeviceSettingsView: View {
    private enum FlashStatus {
        case saved
        case failed

        var message: String {
            switch self {
            case .saved: return L10n.tr("settings.device.flash_saved")
            case .failed: return L10n.tr("settings.device.flash_failed")
            }
        }
    }

    @ObservedObject var controller: VolumeController
    @ObservedObject private var l10n = L10n.shared
    @State private var refreshing = false
    @State private var savingFlash = false
    @State private var flashStatus: FlashStatus?

    var body: some View {
        let _ = l10n.revision
        VStack(alignment: .leading, spacing: 16) {
            PrefRow(label: L10n.tr("settings.device.section.connection")) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isConnected ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(controller.isConnected ? "MOONDROP MM3A" : L10n.tr("settings.device.disconnected"))
                        .font(.system(size: 12.5))
                }

                Text(L10n.tr("settings.device.default_output_format", controller.defaultOutputName))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                HStack(spacing: 14) {
                    MetaItem(icon: "cpu", text: L10n.tr("settings.device.firmware_format", controller.firmwareVersion))
                    MetaItem(icon: "slider.horizontal.3", text: controller.eqSlotShortName)
                    MetaItem(icon: "speaker.wave.2", text: String(format: "%.1f dB", controller.currentPreGainDb))
                }
                .padding(.top, 2)
            }

            Divider()

            PrefRow(label: L10n.tr("settings.device.section.controls")) {
                HStack(spacing: 16) {
                    Toggle(L10n.tr("settings.device.led_toggle"), isOn: Binding(
                        get: { controller.ledEnabled },
                        set: { controller.updateLED($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .disabled(!controller.isConnected)

                    if controller.supportsLRReverse {
                        Toggle(L10n.tr("settings.device.lr_reverse_toggle"), isOn: Binding(
                            get: { controller.lrReversed },
                            set: { controller.updateLRReverse($0) }
                        ))
                        .toggleStyle(.checkbox)
                        .disabled(!controller.isConnected)
                    }
                }

                HStack(spacing: 10) {
                    Button(savingFlash ? L10n.tr("settings.device.save_volume_saving") : L10n.tr("settings.device.save_volume")) {
                        savingFlash = true
                        flashStatus = nil
                        Task {
                            let ok = await controller.saveCurrentVolumeToFlash()
                            savingFlash = false
                            flashStatus = ok ? .saved : .failed
                        }
                    }
                    .disabled(!controller.isConnected || savingFlash || controller.isMuted || controller.effectiveVolume <= 0.0001)
                    .help(controller.isMuted || controller.effectiveVolume <= 0.0001 ? L10n.tr("settings.device.save_volume_muted_help") : "")

                    Button(refreshing ? L10n.tr("settings.device.refresh_reading") : L10n.tr("settings.device.refresh")) {
                        refreshing = true
                        Task {
                            await controller.refreshDeviceInfo()
                            refreshing = false
                        }
                    }
                    .disabled(!controller.isConnected || refreshing)

                    if let flashStatus {
                        Text(flashStatus.message)
                            .font(.system(size: 11))
                            .foregroundStyle(flashStatus == .saved ? .green : .orange)
                    }
                }
                .padding(.top, 2)

                Text(L10n.tr("settings.device.save_volume_hint"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            PrefRow(label: L10n.tr("settings.device.section.peq")) {
                if controller.peqBands.isEmpty {
                    Text(controller.isConnected ? L10n.tr("settings.device.peq_empty_connected") : L10n.tr("settings.device.peq_empty_disconnected"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 4) {
                        HStack {
                            Text(L10n.tr("settings.device.peq.col.band")).frame(width: 36, alignment: .leading)
                            Text(L10n.tr("settings.device.peq.col.type")).frame(width: 72, alignment: .leading)
                            Text(L10n.tr("settings.device.peq.col.frequency")).frame(width: 72, alignment: .trailing)
                            Text(L10n.tr("settings.device.peq.col.q")).frame(width: 52, alignment: .trailing)
                            Text(L10n.tr("settings.device.peq.col.gain")).frame(width: 68, alignment: .trailing)
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                        ForEach(controller.peqBands) { band in
                            HStack {
                                Text("\(band.id + 1)").frame(width: 36, alignment: .leading)
                                Text(band.filterTypeName).frame(width: 72, alignment: .leading)
                                Text(String(format: "%d Hz", band.frequency)).frame(width: 72, alignment: .trailing)
                                Text(String(format: "%.2f", band.q)).frame(width: 52, alignment: .trailing)
                                Text(String(format: "%+.2f dB", band.gain))
                                    .foregroundStyle(band.gain > 0.01 ? Color.orange : .primary)
                                    .frame(width: 68, alignment: .trailing)
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .opacity(band.isEnabled ? 1.0 : 0.45)
                        }
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .animation(.easeInOut(duration: 0.22), value: l10n.revision)
        .animation(.easeInOut(duration: 0.22), value: controller.peqBands.count)
        .animation(.easeInOut(duration: 0.22), value: controller.supportsLRReverse)
    }
}

private struct MetaItem: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
            Text(text)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.secondary)
    }
}

struct AboutSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: VolumeController
    @ObservedObject private var l10n = L10n.shared
    @State private var diagnosticsSaved = false

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2"
        return L10n.tr("settings.about.version_format", short, build)
    }

    private var aboutIconImage: NSImage {
        let resourceName = (colorScheme == .dark) ? "AppIcon-Dark" : "AppIcon-Light"
        if let url = Bundle.main.url(forResource: resourceName, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    var body: some View {
        let _ = l10n.revision
        VStack(spacing: 10) {
            Image(nsImage: aboutIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
                .padding(.top, 6)

            Text("MM3A Control")
                .font(.system(size: 17, weight: .semibold))

            Text(appVersion)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            Text(L10n.tr("settings.about.description"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: "https://github.com/aclgh/MM3AControl") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.tr("settings.about.github_repo"))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                }

                Button(L10n.tr("settings.about.export_diagnostics")) {
                    exportDiagnostics()
                }
                if diagnosticsSaved {
                    Text(L10n.tr("settings.about.diagnostics_exported"))
                        .font(.system(size: 11))
                        .foregroundStyle(.green)
                }
            }
            .padding(.top, 6)

            Text(L10n.tr("settings.about.license"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Divider()
                .padding(.vertical, 4)

            Text(L10n.tr("settings.about.disclaimer"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .animation(.easeInOut(duration: 0.22), value: l10n.revision)
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MM3AControl-diagnostics.txt"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let report = controller.buildDiagnosticsReport()
            if (try? report.write(to: url, atomically: true, encoding: .utf8)) != nil {
                diagnosticsSaved = true
            }
        }
    }
}
