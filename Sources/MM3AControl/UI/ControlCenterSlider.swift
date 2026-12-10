import AppKit
import SwiftUI

/// macOS Control Center / MonitorControl-style capsule pill slider with embedded mute icon and circular knob.
struct ControlCenterSlider: View {
    var value: Double
    var isMuted: Bool
    var isEnabled: Bool = true
    var commitOnRelease: Bool = true
    var onPreview: (Double) -> Void
    var onCommit: (Double) -> Void
    var onToggleMute: () -> Void
    var onScrollDelta: (Double) -> Void

    private let height: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let width = max(height, geo.size.width)
            let displayValue = isMuted ? 0.0 : max(0.0, min(1.0, value))
            let knobSize = height
            let travel = max(0, width - knobSize)
            let fillWidth = knobSize + travel * displayValue

            ZStack(alignment: .leading) {
                // Unfilled dark translucent track
                Capsule()
                    .fill(Color.white.opacity(0.13))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                    )

                // Filled white pill
                Capsule()
                    .fill(Color.white.opacity(isEnabled ? 0.96 : 0.45))
                    .frame(width: fillWidth, height: height)

                // Circular white knob at right end of fill
                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize - 1, height: knobSize - 1)
                    .shadow(color: .black.opacity(0.28), radius: 2.5, x: -0.5, y: 0.5)
                    .offset(x: fillWidth - knobSize + 0.5)
                    .opacity(isEnabled ? 1.0 : 0.55)

                // Speaker icon embedded on the left (handled by DragGesture tap zone to avoid double-triggering)
                Image(systemName: speakerSymbol(for: displayValue, muted: isMuted))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.76))
                    .frame(width: knobSize, height: height)
                    .allowsHitTesting(false)
            }
            .frame(width: width, height: height)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard isEnabled else { return }
                        if abs(drag.translation.width) < 3 && drag.startLocation.x <= knobSize * 0.9 {
                            return
                        }
                        let normalized = max(0.0, min(1.0, (drag.location.x - knobSize / 2.0) / max(1.0, travel)))
                        if commitOnRelease {
                            onPreview(normalized)
                        } else {
                            onCommit(normalized)
                        }
                    }
                    .onEnded { drag in
                        guard isEnabled else { return }
                        if abs(drag.translation.width) < 3 && drag.startLocation.x <= knobSize * 0.9 {
                            onToggleMute()
                            return
                        }
                        let normalized = max(0.0, min(1.0, (drag.location.x - knobSize / 2.0) / max(1.0, travel)))
                        onCommit(normalized)
                    }
            )
            .background(
                ScrollWheelCatcher { deltaY in
                    guard isEnabled else { return }
                    onScrollDelta(deltaY)
                }
            )
        }
        .frame(height: height)
        .opacity(isEnabled ? 1.0 : 0.65)
    }

    private func speakerSymbol(for v: Double, muted: Bool) -> String {
        if muted || v <= 0.001 {
            return "speaker.slash.fill"
        } else if v < 0.34 {
            return "speaker.wave.1.fill"
        } else if v < 0.68 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }
}

/// Captures scroll wheel events over the slider without interfering with drag gestures.
private struct ScrollWheelCatcher: NSViewRepresentable {
    var onScroll: (Double) -> Void

    func makeNSView(context: Context) -> ScrollOverlayView {
        let view = ScrollOverlayView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ScrollOverlayView, context: Context) {
        nsView.onScroll = onScroll
    }

    final class ScrollOverlayView: NSView {
        var onScroll: ((Double) -> Void)?

        override func scrollWheel(with event: NSEvent) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.005 : event.scrollingDeltaY * 0.04
            if abs(delta) > 0.0001 {
                onScroll?(delta)
            }
        }
    }
}
