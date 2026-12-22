// FineTune/FineTuneApp.swift
import SwiftUI
import UserNotifications
import AppKit
import os

private let logger = Logger(subsystem: "com.finetuneapp.FineTune", category: "App")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var audioEngine: AudioEngine?
    var panelController: PanelController?

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let audioEngine = audioEngine else {
            return
        }
        let urlHandler = URLHandler(audioEngine: audioEngine)

        for url in urls {
            urlHandler.handleURL(url)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner])
    }

    /// There may be no icon to click, so opening the app again shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panelController?.open()
        return false
    }

    /// LSUIElement agent — closing the Settings window must not terminate the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct FineTuneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var audioEngine: AudioEngine
    @State private var accessibility: AccessibilityPermissionService
    @State private var mediaKeyStatus: MediaKeyStatus
    @State private var popupVisibility: PopupVisibilityService
    @State private var hudController: HUDWindowController
    @State private var mediaKeyMonitor: MediaKeyMonitor
    @State private var feedbackPlayer: VolumeFeedbackPlayer
    @State private var iconCoordinator: MenuBarIconCoordinator
    @State private var panelController: PanelController
    @State private var shortcutsRegistry: ShortcutsRegistry
    @State private var resolver: TargetAppResolver

    var body: some Scene {
        // The panel and the settings window are plain AppKit windows owned by `PanelController`.
        // SwiftUI still insists on at least one scene.
        Settings { EmptyView() }
    }

    init() {
        // Install crash handler to clean up aggregate devices on abnormal exit
        CrashGuard.install()
        // Destroy any orphaned aggregate devices from previous crashes
        OrphanedTapCleanup.destroyOrphanedDevices()

        let settings = SettingsManager()
        let profileManager = AutoEQProfileManager()
        let permission = AudioRecordingPermission()
        #if DEBUG
        let engine = DemoMode.makeEngine(permission: permission, settings: settings, autoEQ: profileManager)
            ?? AudioEngine(permission: permission, settingsManager: settings, autoEQProfileManager: profileManager)
        #else
        let engine = AudioEngine(permission: permission, settingsManager: settings, autoEQProfileManager: profileManager)
        #endif
        _audioEngine = State(initialValue: engine)

        // Media keys / HUD services — instantiated at app scope so the tap
        // and HUD panel outlive popup open/close cycles.
        let accessibilityService = AccessibilityPermissionService()
        let statusService = MediaKeyStatus()
        let popupService = PopupVisibilityService()
        let hud = HUDWindowController(settingsManager: settings, mediaKeyStatus: statusService, popupVisibility: popupService)
        let feedbackPlayer = VolumeFeedbackPlayer()

        // Wire the interactive Tahoe slider back to the device volume monitor.
        // Mirrors the mute semantics applied for media-key drags (auto-unmute
        // when ramping above 0 from muted; auto-mute when dragging down to 0)
        // so the HUD slider and F11/F12 behave identically.
        hud.volumeWriter = { [weak engine] sliderFraction in
            guard let engine else { return }
            let volumeMonitor = engine.deviceVolumeMonitor
            let deviceID = volumeMonitor.defaultDeviceID
            guard deviceID.isValid else { return }
            let tier = volumeMonitor.outputVolumeBackend(for: deviceID)
            let currentMute = volumeMonitor.muteStates[deviceID] ?? false
            let willBeSilent = sliderFraction <= 0.001
            if currentMute && !willBeSilent {
                volumeMonitor.setMute(for: deviceID, to: false)
            } else if !currentMute && willBeSilent {
                volumeMonitor.setMute(for: deviceID, to: true)
            }
            let gain = VolumeMapping.systemGain(forSliderFraction: sliderFraction, tier: tier)
            volumeMonitor.setVolume(for: deviceID, to: gain)
            feedbackPlayer.requestFeedback(
                gain: VolumeFeedback.gain(tier: tier, sliderFraction: sliderFraction)
            )
        }

        let monitor = MediaKeyMonitor(
            decoder: IOKitMediaKeyDecoder(),
            audioEngine: engine,
            settingsManager: settings,
            accessibility: accessibilityService,
            hudController: hud,
            popupVisibility: popupService,
            mediaKeyStatus: statusService
        )
        monitor.feedbackPlayer = feedbackPlayer
        _accessibility = State(initialValue: accessibilityService)
        _mediaKeyStatus = State(initialValue: statusService)
        _popupVisibility = State(initialValue: popupService)
        _hudController = State(initialValue: hud)
        _mediaKeyMonitor = State(initialValue: monitor)
        _feedbackPlayer = State(initialValue: feedbackPlayer)

        let coordinator = MenuBarIconCoordinator(
            deviceVolumeMonitor: engine.deviceVolumeMonitor as! DeviceVolumeMonitor,
            deviceProvider: engine.deviceMonitor,
            settings: settings
        )
        monitor.iconCoordinator = coordinator
        _iconCoordinator = State(initialValue: coordinator)

        // Render the scene's first frame with the user's chosen style instead of a generic
        // placeholder, so non-speaker styles don't briefly flash a speaker icon at launch.
        let launchVolumeMonitor = engine.deviceVolumeMonitor
        let launchID = launchVolumeMonitor.defaultDeviceID
        let launchState = MenuBarIconState.baseline(
            style: settings.appSettings.menuBarIconStyle,
            volume: launchVolumeMonitor.volumes[launchID] ?? 1.0,
            muted: launchVolumeMonitor.muteStates[launchID] ?? false,
            deviceSymbol: MenuBarDeviceIconResolver.resolveSymbol(
                priorityOrder: settings.devicePriorityOrder,
                outputDevices: engine.deviceMonitor.outputDevices,
                defaultDeviceID: launchID,
                overrideForUID: { settings.getDeviceIconOverride(for: $0) }
            )
        )
        // The fallback must go through the shared canvas too, or the status
        // item launches at natural symbol width and jumps on the first apply().
        let launchIcon = launchState.image.nsImage()
            ?? MenuBarIconImage.systemSymbol("speaker.wave.2").nsImage()!

        // Start Accessibility polling immediately so `isTrustedCached` is live
        // before the user first opens Settings. The trust-flip callback wires
        // the monitor to reconcile its tap state whenever trust changes — this
        // is the single source of truth for retroactive start/stop (a `.onChange`
        // inside the panel would miss flips when the popup is closed).
        accessibilityService.onTrustChanged = { [weak monitor] _ in
            monitor?.reconcile()
        }
        accessibilityService.start()
        monitor.reconcile()

        let panelController = PanelController(audioEngine: engine, popupVisibility: popupService, launchIcon: launchIcon)

        // Global hotkeys (KeyboardShortcuts SPM, Carbon-backed; no Accessibility
        // permission required for the hotkey itself).
        let resolver = TargetAppResolver(
            ownBundleID: Bundle.main.bundleIdentifier ?? "com.finetuneapp.FineTune"
        )
        resolver.start()
        let registry = ShortcutsRegistry(
            settings: settings,
            popupController: panelController,
            resolver: resolver,
            audioEngine: engine,
            hud: hud
        )
        panelController.makeSettingsView = {
            AnyView(SettingsRootView(
                settings: settings,
                audioEngine: engine,
                deviceVolumeMonitor: engine.deviceVolumeMonitor as! DeviceVolumeMonitor,
                accessibility: accessibilityService,
                mediaKeyStatus: statusService,
                mediaKeyMonitor: monitor,
                shortcutsRegistry: registry
            ))
        }
        _panelController = State(initialValue: panelController)
        _shortcutsRegistry = State(initialValue: registry)
        _resolver = State(initialValue: resolver)

        // Deferred until NSApplication is up: the icon has to exist before the coordinator looks
        // for its button and before a hotkey can ask for the panel.
        DispatchQueue.main.async { [coordinator] in
            panelController.start()
            panelController.offerToQuitOriginal()
            coordinator.start()
            registry.start()
            #if DEBUG
            DemoMode.openPanelIfRequested(panelController)
            #endif
        }

        // Pass engine to AppDelegate
        _appDelegate.wrappedValue.audioEngine = engine
        _appDelegate.wrappedValue.panelController = panelController

        if permission.status == .unknown {
            permission.request()
        }

        // DeviceVolumeMonitor is now created and started inside AudioEngine
        // This ensures proper initialization order: deviceMonitor.start() -> deviceVolumeMonitor.start()

        UNUserNotificationCenter.current().delegate = _appDelegate.wrappedValue

        // Flush debounced settings + tear down the CGEventTap before dealloc.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [settings, monitor, accessibilityService, hud, coordinator] _ in
            MainActor.assumeIsolated {
                coordinator.stop()
                monitor.stop()
                accessibilityService.stop()
                hud.shutdown()
                settings.flushSync()
            }
        }
    }
}
