import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var forceDark: Bool = true

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        if forceDark {
            view.appearance = NSAppearance(named: .darkAqua)
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.appearance = forceDark ? NSAppearance(named: .darkAqua) : nil
    }
}

struct PopoverView: View {
    @ObservedObject var controller: VolumeController
    @ObservedObject private var l10n = L10n.shared
    var onOpenSettings: (SettingsTab?) -> Void
    var onQuit: () -> Void

    @State private var isRefreshing = false

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow, forceDark: true)

            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("MOONDROP MM3A")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(controller.isConnected ? 0.90 : 0.45))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 8)

                    Text(readoutText)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(controller.isConnected ? Color.white.opacity(0.65) : Color.orange.opacity(0.85))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(height: 18)

                ControlCenterSlider(
                    value: controller.effectiveVolume,
                    isMuted: controller.isMuted,
                    isEnabled: controller.isConnected,
                    commitOnRelease: controller.commitSliderOnRelease,
                    onPreview: { newVal in
                        controller.previewVolume(newVal)
                    },
                    onCommit: { newVal in
                        controller.commitVolume(newVal, smooth: controller.commitSliderOnRelease, showHUD: false)
                    },
                    onToggleMute: {
                        controller.toggleMute(showHUD: false)
                    },
                    onScrollDelta: { delta in
                        controller.commitVolume(controller.effectiveVolume + delta, smooth: false, showHUD: false)
                    }
                )

                if let warning = controller.hidWarning {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text(warning)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.orange.opacity(0.92))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 8) {
                    if !controller.accessibilityGranted && controller.interceptMediaKeys {
                        Button {
                            onOpenSettings(.keyboard)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 10))
                                Text(L10n.tr("popover.accessibility_needed"))
                                    .font(.system(size: 10.5))
                            }
                            .foregroundStyle(Color.white.opacity(0.48))
                        }
                        .buttonStyle(.plain)
                        .help(L10n.tr("popover.accessibility_help"))
                    }

                    Spacer()

                    PopoverCircleButton(systemName: "gearshape", helpText: L10n.tr("popover.settings_help")) {
                        onOpenSettings(nil)
                    }

                    PopoverCircleButton(
                        systemName: "arrow.clockwise",
                        helpText: L10n.tr("popover.refresh_help"),
                        isSpinning: isRefreshing
                    ) {
                        guard !isRefreshing else { return }
                        isRefreshing = true
                        Task {
                            await controller.refreshDeviceInfo()
                            isRefreshing = false
                        }
                    }

                    PopoverCircleButton(systemName: "xmark", helpText: L10n.tr("popover.quit_help")) {
                        onQuit()
                    }
                }
                .frame(height: 24)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 12)
            .animation(.easeInOut(duration: 0.22), value: l10n.revision)
        }
        .frame(width: 336, height: controller.hidWarning == nil ? 114 : 134)
        .preferredColorScheme(.dark)
    }

    private var readoutText: String {
        let _ = l10n.revision
        if !controller.isConnected {
            return L10n.tr("popover.disconnected")
        }
        if controller.isMuted || controller.effectiveVolume <= 0.0001 {
            return L10n.tr("popover.muted")
        }
        return String(format: "%d%% · %.1f dB", controller.volumePercentage, controller.currentPreGainDb)
    }
}

private struct PopoverCircleButton: View {
    let systemName: String
    let helpText: String
    var isSpinning: Bool = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(Color.white.opacity(hovering ? 0.36 : 0.16), lineWidth: 1)
                    .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0.03)))
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isSpinning ? 0.28 : (hovering ? 0.88 : 0.48)))
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering = $0 }
    }
}
