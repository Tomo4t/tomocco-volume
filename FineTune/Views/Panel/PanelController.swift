// FineTune/Views/Panel/PanelController.swift
import AppKit
import SwiftUI

/// Borderless panel that can take keyboard focus without activating the app, so opening it
/// never pulls the person out of what they are doing.
private final class MixerPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Owns the menu bar icon and the glass panel that drops down from it.
@MainActor
final class PanelController: NSObject, MenuBarPopupControlling {
    static let closeDuration: TimeInterval = 0.2

    /// `MenuBarIconCoordinator` finds the menu bar button by this title to keep its icon current.
    static let statusItemTitle = "FineTune"

    private let audioEngine: AudioEngine
    private let popupVisibility: PopupVisibilityService
    private let launchIcon: NSImage
    private let model = PanelModel()

    /// Builds the settings window's content. Set after init because it needs the shortcuts
    /// registry, which in turn needs this controller.
    var makeSettingsView: (() -> AnyView)?


    private var statusItem: NSStatusItem?
    private var panel: MixerPanel?
    private var settingsWindow: NSWindow?
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private var closeTask: Task<Void, Never>?

    init(audioEngine: AudioEngine, popupVisibility: PopupVisibilityService, launchIcon: NSImage) {
        self.audioEngine = audioEngine
        self.popupVisibility = popupVisibility
        self.launchIcon = launchIcon
    }

    /// Puts the icon in the menu bar. Call once the app has finished launching.
    func start() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = launchIcon
        item.button?.setAccessibilityTitle(Self.statusItemTitle)
        item.button?.toolTip = "Volume"
        statusItem = item

        // Reacting on mouse-down, like Control Center does, rather than on the button's own
        // mouse-up action. Swallowing the event also keeps the button from un-highlighting.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleMouseDown(event) } ? nil : event
        }
    }

    func toggle() {
        model.isOpen ? close() : open()
    }

    // MARK: - Mouse

    /// Returns true when the click was on the menu bar icon and has been dealt with.
    private func handleMouseDown(_ event: NSEvent) -> Bool {
        guard let button = statusItem?.button, let window = event.window else { return false }
        if window === button.window {
            if event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                close()
                showMenu(from: button)
            } else {
                toggle()
            }
            return true
        }
        if window === settingsWindow { close() }
        return false
    }

    // MARK: - Opening and closing

    func open() {
        guard let button = statusItem?.button, let iconWindow = button.window else { return }
        closeTask?.cancel()
        closeTask = nil

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.appearance = audioEngine.settingsManager.appSettings.appearance.nsAppearance

        let icon = iconWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = iconWindow.screen ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? icon
        let width = MixerPanelView.width + MixerPanelView.margin * 2
        let top = icon.minY - 7
        let height = max(240, min(900, top - bounds.minY - 8))
        // The glass may sit flush with the screen margin; only its see-through border overhangs.
        let overhang = MixerPanelView.margin - 8
        let x = min(max(icon.midX - width / 2, bounds.minX - overhang), bounds.maxX - width + overhang)

        panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
        model.maxHeight = height
        model.anchor = UnitPoint(x: (icon.midX - x) / width, y: 0)

        panel.orderFrontRegardless()
        panel.makeKey()
        popupVisibility.isVisible = true
        button.highlight(true)
        audioEngine.permission.refreshStatus()

        // Global monitors only report clicks in other apps, so anything they see is "outside".
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }

        // One turn later, so the closed state has been drawn and there is something to animate from.
        DispatchQueue.main.async { [model] in model.isOpen = true }
    }

    func close() {
        guard panel?.isVisible == true, closeTask == nil else { return }
        model.isOpen = false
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

    private func makePanel() -> MixerPanel {
        let panel = MixerPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.onCancel = { [weak self] in self?.close() }

        let host = NSHostingView(rootView: MixerPanelView(model: model, audioEngine: audioEngine))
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
