import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSToolbarDelegate, NSWindowDelegate {
    private let controller: VolumeController
    private lazy var shortcutRecorder = ShortcutRecordingCoordinator(controller: controller)
    private var window: NSWindow?
    private let containerView = NSView()
    private var currentHostingView: NSView?
    private var selectedTab: SettingsTab = .general
    private var transitionID: UInt64 = 0
    private var cancellables: Set<AnyCancellable> = []

    private let windowWidth: CGFloat = 608

    init(controller: VolumeController) {
        self.controller = controller
        super.init()
        L10n.shared.$revision
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshLocalization()
            }
            .store(in: &cancellables)

        Publishers.Merge(
            controller.$autoHeadroomFromPEQ.map { _ in () },
            controller.$launchAtLoginIssue.map { _ in () }
        )
        .dropFirst(2)
        .receive(on: RunLoop.main)
        .sink { [weak self] in
            guard let self, self.selectedTab == .general else { return }
            self.animateWindowHeightToFit(animated: true)
        }
        .store(in: &cancellables)

        controller.$useCustomShortcuts
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if !enabled {
                    self.shortcutRecorder.stopRecording()
                }
                guard self.selectedTab == .keyboard else { return }
                self.animateWindowHeightToFit(animated: true)
            }
            .store(in: &cancellables)

        Publishers.Merge(
            controller.$peqBands.map { _ in () },
            controller.$supportsLRReverse.map { _ in () }
        )
        .dropFirst(2)
        .receive(on: RunLoop.main)
        .sink { [weak self] in
            guard let self, self.selectedTab == .device else { return }
            self.animateWindowHeightToFit(animated: true)
        }
        .store(in: &cancellables)
    }

    func show(tab: SettingsTab? = nil) {
        if let tab, window == nil {
            selectedTab = tab
        }
        let win = ensureWindow()
        if let tab, tab != selectedTab {
            shortcutRecorder.stopRecording()
            selectedTab = tab
            win.toolbar?.selectedItemIdentifier = tab.toolbarIdentifier
            updateContentView(resizeAnimated: win.isVisible)
        }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        controller.refreshAccessibilityAndTap()
        if controller.isConnected && controller.peqBands.isEmpty {
            Task {
                await controller.refreshDeviceInfo()
            }
        }
    }

    private func ensureWindow() -> NSWindow {
        if let window { return window }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: windowWidth, height: 390),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = selectedTab.title
        win.toolbarStyle = .preference
        win.isReleasedWhenClosed = false
        win.delegate = self

        containerView.wantsLayer = true
        win.contentView = containerView

        let toolbar = NSToolbar(identifier: "MM3AControlSettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.selectedItemIdentifier = selectedTab.toolbarIdentifier
        win.toolbar = toolbar

        self.window = win
        updateContentView(resizeAnimated: false)
        win.center()
        return win
    }

    private func makeCurrentTabView() -> AnyView {
        switch selectedTab {
        case .general:
            return AnyView(GeneralSettingsView(controller: controller))
        case .keyboard:
            return AnyView(KeyboardSettingsView(controller: controller, recorder: shortcutRecorder))
        case .device:
            return AnyView(DeviceSettingsView(controller: controller))
        case .about:
            return AnyView(AboutSettingsView(controller: controller))
        }
    }

    private func updateContentView(resizeAnimated: Bool) {
        guard let win = window else { return }
        win.title = selectedTab.title

        let view = makeCurrentTabView()
        let newHosting = NSHostingView(rootView: view.frame(width: windowWidth))
        newHosting.wantsLayer = true
        let fitting = newHosting.fittingSize
        let newContentSize = NSSize(width: windowWidth, height: max(250, fitting.height))

        let oldFrame = win.frame
        let newFrameRect = win.frameRect(forContentRect: NSRect(origin: .zero, size: newContentSize))
        let targetFrame = NSRect(
            x: oldFrame.origin.x,
            y: oldFrame.maxY - newFrameRect.height,
            width: windowWidth,
            height: newFrameRect.height
        )

        transitionID &+= 1
        let activeTransition = transitionID
        let oldView = currentHostingView
        currentHostingView = newHosting

        if !resizeAnimated || oldView == nil {
            for subview in containerView.subviews {
                subview.removeFromSuperview()
            }
            win.setFrame(targetFrame, display: true)
            newHosting.frame = containerView.bounds
            newHosting.autoresizingMask = [.width, .height]
            newHosting.alphaValue = 1.0
            containerView.addSubview(newHosting)
            return
        }

        // Pin both old and new views to the top edge of containerView while height animates.
        oldView?.autoresizingMask = [.width, .minYMargin]

        newHosting.frame = NSRect(
            x: 0,
            y: containerView.bounds.height - newContentSize.height,
            width: newContentSize.width,
            height: newContentSize.height
        )
        newHosting.autoresizingMask = [.width, .minYMargin]
        newHosting.alphaValue = 0.0
        containerView.addSubview(newHosting)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            win.animator().setFrame(targetFrame, display: true)
            oldView?.animator().alphaValue = 0.0
            newHosting.animator().alphaValue = 1.0
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                for subview in self.containerView.subviews where subview !== self.currentHostingView {
                    subview.removeFromSuperview()
                }
                if self.transitionID == activeTransition {
                    newHosting.frame = self.containerView.bounds
                    newHosting.autoresizingMask = [.width, .height]
                    newHosting.alphaValue = 1.0
                }
            }
        }
    }

    private func refreshLocalization() {
        guard let win = window else { return }
        win.title = selectedTab.title
        if let toolbar = win.toolbar {
            for item in toolbar.items {
                if let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == item.itemIdentifier }) {
                    item.label = tab.title
                }
            }
        }
        animateWindowHeightToFit(animated: win.isVisible)
    }

    private func animateWindowHeightToFit(animated: Bool) {
        guard let win = window else { return }
        guard animated, win.isVisible, let hosting = currentHostingView else {
            updateContentView(resizeAnimated: false)
            return
        }

        let measurer = NSHostingView(rootView: makeCurrentTabView().frame(width: windowWidth))
        let fitting = measurer.fittingSize
        let newContentSize = NSSize(width: windowWidth, height: max(250, fitting.height))

        let oldFrame = win.frame
        let newFrameRect = win.frameRect(forContentRect: NSRect(origin: .zero, size: newContentSize))
        let targetFrame = NSRect(
            x: oldFrame.origin.x,
            y: oldFrame.maxY - newFrameRect.height,
            width: windowWidth,
            height: newFrameRect.height
        )

        guard abs(targetFrame.height - oldFrame.height) > 0.5 else { return }

        transitionID &+= 1
        let activeTransition = transitionID

        hosting.autoresizingMask = [.width, .minYMargin]
        hosting.frame = NSRect(
            x: 0,
            y: containerView.bounds.height - newContentSize.height,
            width: newContentSize.width,
            height: newContentSize.height
        )

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ctx.allowsImplicitAnimation = true
            win.animator().setFrame(targetFrame, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.transitionID == activeTransition else { return }
                hosting.frame = self.containerView.bounds
                hosting.autoresizingMask = [.width, .height]
            }
        }
    }

    @objc private func selectToolbarTab(_ sender: NSToolbarItem) {
        guard let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier }) else {
            return
        }
        guard tab != selectedTab else { return }
        shortcutRecorder.stopRecording()
        selectedTab = tab
        window?.toolbar?.selectedItemIdentifier = tab.toolbarIdentifier
        updateContentView(resizeAnimated: true)
        if tab == .device && controller.isConnected && controller.peqBands.isEmpty {
            Task { await controller.refreshDeviceInfo() }
        } else if tab == .keyboard {
            controller.refreshAccessibilityAndTap()
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        shortcutRecorder.stopRecording()
    }

    func windowDidResignKey(_ notification: Notification) {
        shortcutRecorder.stopRecording()
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == itemIdentifier }) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(selectToolbarTab(_:))
        return item
    }
}
