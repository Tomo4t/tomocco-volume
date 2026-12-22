// FineTune/Views/Panel/PanelController.swift
import AppKit
import CoreAudio
import SwiftUI

/// Owns the glass panel. It opens beside Control Center, together with it, or below the app's own
/// menu bar icon if the person has switched that on.
@MainActor
final class PanelController: NSObject, MenuBarPopupControlling {
    private static let openDuration: TimeInterval = 0.36
    private static let closeDuration: TimeInterval = 0.2

    /// `MenuBarIconCoordinator` finds the menu bar button by this title to keep its icon current.
    static let statusItemTitle = "FineTune"

    private let audioEngine: AudioEngine
    private let popupVisibility: PopupVisibilityService
    private let launchIcon: NSImage
    private let model = PanelModel()

    /// Builds the settings window's content. Set after init because it needs the shortcuts
    /// registry, which in turn needs this controller.
    var makeSettingsView: (() -> AnyView)?

    private let controlCenter = ControlCenterWatcher()
    private var statusItem: NSStatusItem?
    private var panel: GlassPanel?
    private var settingsWindow: NSWindow?
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private var closeTask: Task<Void, Never>?
    /// The person clicked in the panel. That dismisses Control Center, but the panel stays until
    /// they click somewhere else.
    private var isKeptOpen = false
    /// The panel grows out of this point of its window (from the top left, 0 to 1).
    private var anchor = CGPoint(x: 1, y: 0)

    init(audioEngine: AudioEngine, popupVisibility: PopupVisibilityService, launchIcon: NSImage) {
        self.audioEngine = audioEngine
        self.popupVisibility = popupVisibility
        self.launchIcon = launchIcon
    }

    /// Call once the app has finished launching.
    func start() {
        guard localMonitor == nil else { return }

        // Reacting on mouse-down, like Control Center does, rather than on the button's own
        // mouse-up action. Swallowing the event also keeps the button from un-highlighting.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.handleMouseDown(event) ? nil : event
        }

        controlCenter.onOpen = { [weak self] screen, menuBarHeight in
            self?.open(.besideControlCenter(screen, menuBarHeight: menuBarHeight))
        }
        controlCenter.onClose = { [weak self] in
            guard let self, self.model.isBesideControlCenter, !self.isKeptOpen else { return }
            self.close()
        }
        controlCenter.start()
        followIconSetting()
    }

    func toggle() {
        if model.isOpen { close() } else { open() }
    }

    /// From the icon if there is one, otherwise where Control Center would be.
    func open() {
        if let button = statusItem?.button, button.window != nil {
            open(.belowIcon(button))
        } else if let screen = NSScreen.main ?? NSScreen.screens.first {
            open(.corner(screen))
        }
    }

    // MARK: - Menu bar icon

    private func followIconSetting() {
        withObservationTracking {
            setIconShown(audioEngine.settingsManager.appSettings.showsMenuBarIcon || !ControlCenterWatcher.isSupported)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followIconSetting() }
        }
    }

    private func setIconShown(_ isShown: Bool) {
        if isShown, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = launchIcon
            item.button?.setAccessibilityTitle(Self.statusItemTitle)
            item.button?.toolTip = "Volume"
            statusItem = item
        } else if !isShown, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    // MARK: - Mouse

    /// Returns true when the click was on the menu bar icon and has been dealt with.
    private func handleMouseDown(_ event: NSEvent) -> Bool {
        guard let window = event.window else { return false }
        if window === panel {
            // The window is larger than the tiles, and only they count.
            guard isOnTiles(event.locationInWindow, in: window) else {
                close()
                return true
            }
            isKeptOpen = true
            panel?.makeKey()
            return false
        }
        if let button = statusItem?.button, window === button.window {
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                close()
                showMenu(from: button)
            } else {
                toggle()
            }
            return true
        }
        close()
        return false
    }

    private func isOnTiles(_ point: NSPoint, in window: NSWindow) -> Bool {
        let margin = MixerPanelView.margin
        let x = point.x - margin.left, y = window.frame.height - point.y - margin.top
        return (0...MixerPanelView.width).contains(x) && (0...model.tilesHeight).contains(y)
    }

    // MARK: - Opening and closing

    private enum Placement {
        case belowIcon(NSStatusBarButton)
        /// The top right corner, right where Control Center has its tiles.
        case corner(NSScreen)
        /// One more column to the left of Control Center's own.
        case besideControlCenter(NSScreen, menuBarHeight: CGFloat)
    }

    private func open(_ placement: Placement) {
        closeTask?.cancel()
        closeTask = nil
        isKeptOpen = false

        let panel = self.panel ?? makePanel()
        self.panel = panel
        if #available(macOS 26.0, *) {
            panel.appearance = NSAppearance(named: .darkAqua)
        } else {
            panel.appearance = audioEngine.settingsManager.appSettings.appearance.nsAppearance
        }

        // Where the tiles go: left edge, top edge, and how far down they may reach.
        let left: CGFloat, top: CGFloat, bottom: CGFloat
        var isBeside = false
        switch placement {
        case .belowIcon(let button):
            guard let iconWindow = button.window else { return }
            let icon = iconWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let bounds = (iconWindow.screen ?? NSScreen.main)?.visibleFrame ?? icon
            let inset = ControlCenterWatcher.columnInset
            left = min(max(icon.midX - MixerPanelView.width / 2, bounds.minX + inset), bounds.maxX - MixerPanelView.width - inset)
            top = icon.minY - ControlCenterWatcher.topInset
            bottom = bounds.minY
            button.highlight(true)
        case .corner(let screen):
            left = Self.columnLeft(0, on: screen)
            top = screen.visibleFrame.maxY - ControlCenterWatcher.topInset
            bottom = screen.visibleFrame.minY
        case .besideControlCenter(let screen, let menuBarHeight):
            isBeside = true
            left = Self.columnLeft(1, on: screen)
            top = screen.frame.maxY - menuBarHeight - ControlCenterWatcher.topInset
                - (Self.isPrivacyLabelShown ? ControlCenterWatcher.privacyLabelHeight : 0)
            bottom = screen.visibleFrame.minY
        }

        let margin = MixerPanelView.margin
        let maxHeight = max(240, min(900, top - bottom - 8))
        let frame = NSRect(
            x: left - margin.left,
            y: top - maxHeight - margin.bottom,
            width: margin.left + MixerPanelView.width + margin.right,
            height: margin.top + maxHeight + margin.bottom
        )
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        model.maxHeight = maxHeight
        model.isBesideControlCenter = isBeside
        if case .belowIcon(let button) = placement, let iconWindow = button.window {
            anchor = CGPoint(x: (iconWindow.frame.midX - frame.minX) / frame.width, y: 0)
        } else {
            anchor = CGPoint(x: 1, y: 0)
        }

        panel.orderFrontRegardless()
        // Taking the keyboard would dismiss Control Center.
        if !isBeside { panel.makeKey() }
        popupVisibility.isVisible = true
        audioEngine.permission.refreshStatus()

        // Global monitors only report clicks in other apps, so anything they see is "outside".
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                guard let self else { return }
                // While Control Center is up, the two close together: a click in it is not outside.
                if self.model.isBesideControlCenter && self.controlCenter.isOpen { return }
                self.close()
            }
        }

        model.isOpen = true
        animatePanel(open: true)
    }

    private func animatePanel(open: Bool) {
        let scale: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : model.isBesideControlCenter ? 0.92 : 0.6
        panel?.animate(open: open, scale: scale, anchor: anchor, duration: open ? Self.openDuration : Self.closeDuration)
    }

    /// Left edge of the tiles in the given column, counted from the right.
    private static func columnLeft(_ column: CGFloat, on screen: NSScreen) -> CGFloat {
        let step = ControlCenterWatcher.columnWidth + ControlCenterWatcher.columnGap
        return screen.frame.maxX - ControlCenterWatcher.columnInset - ControlCenterWatcher.columnWidth - step * column
    }

    /// While an app uses the microphone or records the screen, Control Center names it above its
    /// tiles and moves them down.
    private static var isPrivacyLabelShown: Bool {
        guard let processes = try? AudioObjectID.readProcessList() else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return processes.contains { process in
            guard process.readProcessIsReadingInput(), (try? process.readProcessPID()) != ownPID else { return false }
            // Siri listens all the time without being named.
            let bundleID = process.readProcessBundleID()?.lowercased() ?? ""
            return !["corespeech", "siri", "assistant", "coreaudio"].contains { bundleID.contains($0) }
        }
    }

    func close() {
        guard panel?.isVisible == true, closeTask == nil else { return }
        model.isOpen = false
        animatePanel(open: false)
        isKeptOpen = false
        popupVisibility.isVisible = false
        statusItem?.button?.highlight(false)
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil

        closeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.closeDuration + 0.05))
            guard !Task.isCancelled, let self else { return }
            self.panel?.orderOut(nil)
            self.closeTask = nil
        }
    }

    private func makePanel() -> GlassPanel {
        let panel = GlassPanel()
        panel.onCancel = { [weak self] in self?.close() }

        let host = NSHostingView(rootView: MixerPanelView(
            model: model,
            audioEngine: audioEngine,
            onOpenSettings: { [weak self] in self?.openSettings() }
        ))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    // MARK: - Right-click menu

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let ignored = audioEngine.settingsManager.getIgnoredAppInfo()
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        if !ignored.isEmpty {
            let submenu = NSMenu()
            for info in ignored {
                let item = NSMenuItem(title: info.displayName, action: #selector(controlAgain(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = info.persistenceIdentifier
                submenu.addItem(item)
            }
            let parent = NSMenuItem(title: "Control Again", action: nil, keyEquivalent: "")
            parent.submenu = submenu
            menu.addItem(parent)
            menu.addItem(.separator())
        }

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit \(Self.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))

        button.highlight(true)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
        button.highlight(false)
    }

    @objc private func controlAgain(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String else { return }
        audioEngine.unignoreApp(identifier)
    }

    @objc func openSettings() {
        close()
        guard let makeSettingsView else { return }
        let window = settingsWindow ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: makeSettingsView()))
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = "\(Self.appName) Settings"
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
            return window
        }()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Two mixers rerouting the same apps would fight over them, so the original has to go first.
    func offerToQuitOriginal() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.finetuneapp.FineTune")
        guard !running.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "FineTune is still running"
        alert.informativeText = "\(Self.appName) replaces it. If both run at once they change each other's volumes."
        alert.addButton(withTitle: "Quit FineTune")
        alert.addButton(withTitle: "Keep Both")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            running.forEach { $0.terminate() }
        }
    }

    static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Volume"
    }
}
