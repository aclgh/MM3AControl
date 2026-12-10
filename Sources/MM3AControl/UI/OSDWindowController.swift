import AppKit
import SwiftUI

private struct OSDState {
    var volume: Double = 0.0
    var isMuted: Bool = false
    var db: Double = -1.5
    var steps: Int = 16
}

@MainActor
final class OSDWindowController {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var state = OSDState()

    func show(volume: Double, isMuted: Bool, db: Double, steps: Int = 16, displayMode: OSDDisplayMode = .mouseScreen) {
        state = OSDState(volume: volume, isMuted: isMuted, db: db, steps: steps)
        let panel = ensurePanel()
        panel.contentView = NSHostingView(rootView: OSDHudView(volume: volume, isMuted: isMuted, db: db, steps: steps))

        if let screen = targetScreen(for: displayMode) {
            let size = NSSize(width: 200, height: 190)
            let frame = screen.visibleFrame
            let x = frame.midX - size.width / 2.0
            let y = frame.minY + 120.0
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                panel.animator().alphaValue = 0.0
            } completionHandler: {
                Task { @MainActor in
                    if panel.alphaValue <= 0.01 {
                        panel.orderOut(nil)
                    }
                }
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: item)
    }

    private func targetScreen(for mode: OSDDisplayMode) -> NSScreen? {
        switch mode {
        case .mouseScreen:
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        case .mainScreen:
            return NSScreen.screens.first(where: { $0.frame.origin == .zero })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 190),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        self.panel = p
        return p
    }
}

private struct OSDHudView: View {
    let volume: Double
    let isMuted: Bool
    let db: Double
    let steps: Int

    private var displaySegments: Int {
        steps == 20 ? 20 : 16
    }

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, forceDark: true)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                )

            VStack(spacing: 12) {
                Spacer(minLength: 8)

                Image(systemName: iconName)
                    .font(.system(size: 62, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(height: 76)

                Text(isMuted || volume <= 0.0001 ? L10n.tr("osd.muted") : String(format: "%.1f dB", db))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.65))

                HStack(spacing: 2.5) {
                    let segCount = displaySegments
                    let segWidth = (164.0 - CGFloat(segCount - 1) * 2.5) / CGFloat(segCount)
                    let exactFilled = isMuted ? 0.0 : (volume * Double(segCount))
                    ForEach(0..<segCount, id: \.self) { idx in
                        let fill = max(0.0, min(1.0, exactFilled - Double(idx)))
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(Color.white.opacity(0.18))
                            if fill > 0.001 {
                                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                    .fill(Color.white.opacity(0.95))
                                    .frame(width: segWidth * fill)
                            }
                        }
                        .frame(width: segWidth, height: 8)
                    }
                }
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 16)
        }
        .frame(width: 200, height: 190)
        .preferredColorScheme(.dark)
    }

    private var iconName: String {
        if isMuted || volume <= 0.0001 {
            return "speaker.slash.fill"
        } else if volume < 0.34 {
            return "speaker.wave.1.fill"
        } else if volume < 0.68 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }
}
