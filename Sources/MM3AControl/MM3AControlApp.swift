import AppKit
import Combine
import SwiftUI

@main
struct MM3AControlEntry {
    static let reopenNotificationName = Notification.Name("com.aclgh.MM3AControl.reopenSettings")

    static func main() {
        if CommandLine.arguments.contains("--probe") {
            exit(ProbeRunner.run())
        }

        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0 != .current }
            if let existing = others.first {
                DistributedNotificationCenter.default().postNotificationName(
                    reopenNotificationName,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
                existing.activate()
                exit(0)
            }
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

enum ProbeRunner {
    static func run() -> Int32 {
        let hid = MM3AHIDController()
        let connectSem = DispatchSemaphore(value: 0)
        hid.onConnectionChanged = { connected in
            if connected { connectSem.signal() }
        }
        hid.start()
        if !hid.isConnected {
            _ = connectSem.wait(timeout: .now() + 1.5)
        }

        let audio = AudioOutputMonitor.currentDefaultOutputInfo()
        print("Default CoreAudio Output: \(audio.name ?? L10n.tr("audio.unknown_device")) (isMM3A=\(audio.isMM3A))")

        final class Box: @unchecked Sendable { var snap: MM3ADeviceSnapshot? }
        let box = Box()
        let doneSem = DispatchSemaphore(value: 0)
        Task.detached {
            box.snap = await hid.readSnapshot()
            doneSem.signal()
        }
        _ = doneSem.wait(timeout: .now() + 8.0)

        guard let snap = box.snap else {
            print("MM3A HID Device: NOT CONNECTED or READ FAILED")
            hid.stop()
            return 1
        }

        print("MM3A HID Connected: YES (VID=0x35D8, PID=0x012E)")
        print("HID Framing Mode: \(snap.frameModeDescription)")
        print("Firmware Version: \(snap.firmwareVersion)")
        print("Active EQ Slot: \(snap.eqSlotName)")
        print(String(format: "Current PRE_GAIN: %.2f dB", snap.preGainDb))
        print(String(format: "Recommended Safe Max PRE_GAIN: %.1f dB (PEQ Peak: %+.2f dB)", snap.recommendedMaxPreGainDb, snap.maxPositiveBandGainDb))
        print("LED Enabled: \(snap.ledEnabled)")
        print("L/R Reversed: \(snap.lrReversed.map { "\($0)" } ?? "unsupported on this firmware")")
        print("PEQ Bands (\(snap.peqBands.count)):")
        for b in snap.peqBands {
            print(String(format: "  Band %d: %@  %5d Hz  Q=%.2f  gain=%+.2f dB", b.id + 1, b.filterTypeName, b.frequency, b.q, b.gain))
        }

        hid.stop()
        return 0
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let controller = VolumeController()
    private let osdController = OSDWindowController()
    private lazy var settingsController = SettingsWindowController(controller: controller)

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var eventMonitor: Any?
    private var scrollMonitor: Any?
    private var reopenObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []
    private lazy var mm3aMenuBarImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuBarMM3A", withExtension: "svg") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupStatusItem()
        setupPopover()

        controller.onShowOSD = { [weak self] volume, muted, db, steps, displayMode in
            self?.osdController.show(volume: volume, isMuted: muted, db: db, steps: steps, displayMode: displayMode)
        }

        Publishers.CombineLatest4(
            controller.$volume,
            controller.$isMuted,
            controller.$isConnected,
            controller.$menuBarIconStyle
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusButtonIcon()
        }
        .store(in: &cancellables)

        controller.$hideMenuBarIcon
            .receive(on: RunLoop.main)
            .sink { [weak self] hide in
                guard let self else { return }
                if hide && self.popover.isShown {
                    self.popover.performClose(nil)
                }
                self.statusItem.isVisible = !hide
            }
            .store(in: &cancellables)

        controller.$hidError
            .receive(on: RunLoop.main)
            .sink { [weak self] error in
                guard let self else { return }
                self.popover.contentSize = NSSize(width: 336, height: error == nil ? 114 : 134)
            }
            .store(in: &cancellables)

        L10n.shared.$revision
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.statusItem.button?.toolTip = L10n.tr("statusbar.tooltip")
            }
            .store(in: &cancellables)

        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: MM3AControlEntry.reopenNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.settingsController.show()
            }
        }

        controller.start()
        statusItem.isVisible = !controller.hideMenuBarIcon
        updateStatusButtonIcon()
        showOnboardingIfNeeded()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        if let reopenObserver {
            DistributedNotificationCenter.default().removeObserver(reopenObserver)
            self.reopenObserver = nil
        }
        controller.stop()
    }

    private func showOnboardingIfNeeded() {
        guard !controller.hasCompletedOnboarding else { return }
        controller.hasCompletedOnboarding = true
        guard !controller.accessibilityGranted && controller.interceptMediaKeys else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L10n.tr("onboarding.title")
            alert.informativeText = L10n.tr("onboarding.message")
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.tr("onboarding.open_settings"))
            alert.addButton(withTitle: L10n.tr("onboarding.later"))
            if alert.runModal() == .alertFirstButtonReturn {
                self.settingsController.show(tab: .keyboard)
            }
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "MM3A Control")
        let settingsItem = NSMenuItem(
            title: L10n.tr("menu.settings"),
            action: #selector(openSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MM3A Control", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 28.0)
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = L10n.tr("statusbar.tooltip")

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let button = self.statusItem.button, !self.popover.isShown else {
                return event
            }
            if event.window == button.window {
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.004 : event.scrollingDeltaY * 0.03
                if abs(delta) > 0.0005 && self.controller.isConnected {
                    self.controller.commitVolume(self.controller.effectiveVolume + delta, smooth: false, showHUD: true)
                }
                return nil
            }
            return event
        }
    }

    private func setupPopover() {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self

        let root = PopoverView(
            controller: controller,
            onOpenSettings: { [weak self] tab in
                self?.popover.performClose(nil)
                self?.settingsController.show(tab: tab)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        pop.contentViewController = hosting
        pop.contentSize = NSSize(width: 336, height: 114)
        self.popover = pop
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: controller.isMuted ? L10n.tr("menu.unmute") : L10n.tr("menu.mute"), action: #selector(toggleMuteFromMenu), keyEquivalent: "m")
            menu.addItem(.separator())
            menu.addItem(withTitle: L10n.tr("menu.settings"), action: #selector(openSettingsFromMenu), keyEquivalent: ",")
            menu.addItem(withTitle: L10n.tr("menu.quit"), action: #selector(quitFromMenu), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }

        togglePopover()
    }

    @objc private func toggleMuteFromMenu() {
        controller.toggleMute(showHUD: true)
    }

    @objc private func openSettingsFromMenu() {
        settingsController.show()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.contentSize = NSSize(width: 336, height: controller.hidWarning == nil ? 114 : 134)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installOutsideClickMonitor()
        }
    }

    private func installOutsideClickMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.popover.performClose(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }

    private func updateStatusButtonIcon() {
        guard let button = statusItem.button else { return }
        let canvasSize = NSSize(width: 20, height: 18)
        let isConnected = controller.isConnected
        button.appearsDisabled = !isConnected

        if controller.menuBarIconStyle == .mm3aSpeaker, let mm3aImage = mm3aMenuBarImage {
            let isMutedState = controller.isMuted || controller.effectiveVolume <= 0.0001
            let fraction: CGFloat
            if !isConnected {
                fraction = 0.6
            } else if isMutedState {
                fraction = 0.45
            } else {
                fraction = 1.0
            }

            let img = NSImage(size: canvasSize, flipped: false) { rect in
                let side: CGFloat = 16.5
                let drawRect = NSRect(
                    x: (rect.width - side) / 2.0,
                    y: (rect.height - side) / 2.0,
                    width: side,
                    height: side
                )
                if let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.saveGState()
                    ctx.setAlpha(fraction)
                    mm3aImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    ctx.restoreGState()
                } else {
                    mm3aImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: fraction)
                }

                if isConnected && isMutedState {
                    let slash = NSBezierPath()
                    slash.move(to: NSPoint(x: drawRect.minX + 1.5, y: drawRect.maxY - 1.5))
                    slash.line(to: NSPoint(x: drawRect.maxX - 1.5, y: drawRect.minY + 1.5))
                    slash.lineWidth = 1.6
                    slash.lineCapStyle = .round
                    NSColor.black.setStroke()
                    slash.stroke()
                }
                return true
            }
            img.isTemplate = true
            button.image = img
            return
        }

        let symbol: String
        if !isConnected {
            symbol = "speaker.badge.exclamationmark"
        } else if controller.isMuted || controller.effectiveVolume <= 0.0001 {
            symbol = "speaker.slash.fill"
        } else if controller.effectiveVolume < 0.34 {
            symbol = "speaker.wave.1.fill"
        } else if controller.effectiveVolume < 0.68 {
            symbol = "speaker.wave.2.fill"
        } else {
            symbol = "speaker.wave.3.fill"
        }

        let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        let img = NSImage(size: canvasSize, flipped: false) { rect in
            guard let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: L10n.tr("statusbar.accessibility"))?.withSymbolConfiguration(cfg) else {
                return false
            }
            let sz = sym.size
            let drawRect = NSRect(
                x: (rect.width - sz.width) / 2.0,
                y: (rect.height - sz.height) / 2.0,
                width: sz.width,
                height: sz.height
            )
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.setAlpha(isConnected ? 1.0 : 0.6)
                sym.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                ctx.restoreGState()
            } else {
                sym.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: isConnected ? 1.0 : 0.6)
            }
            return true
        }
        img.isTemplate = true
        button.image = img
    }
}
