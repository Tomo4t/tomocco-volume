// FineTune/Views/Previews/DemoMode.swift
#if DEBUG
import AppKit
import AudioToolbox
import SwiftUI

/// Runs the real app with made-up apps in the list, so the panel can be looked at on a machine
/// where nothing is playing (the build server). Debug builds only.
///
///     "Tomocco Volume" --demo plain --look dark
@MainActor
enum DemoMode {
    enum Scene: String { case plain, sharing, many, empty, permission }

    static let scene: Scene? = argument("--demo").map { Scene(rawValue: $0) ?? .plain }
    /// Leaves opening the panel to a real click on Control Center.
    private static let waitsForControlCenter = CommandLine.arguments.contains("--control-center")
    private static let isLight = argument("--look") == "light"
    private static var backdrop: NSWindow?

    private static func argument(_ name: String) -> String? {
        let all = CommandLine.arguments
        guard let index = all.firstIndex(of: name) else { return nil }
        return index + 1 < all.count ? all[index + 1] : ""
    }

    static func makeEngine(
        permission: AudioRecordingPermission,
        settings: SettingsManager,
        autoEQ: AutoEQProfileManager
    ) -> AudioEngine? {
        guard let scene else { return nil }
        permission.refreshStatus()

        var app = settings.appSettings
        app.appearance = isLight ? .light : .dark
        app.mediaKeyControlEnabled = false
        app.showsMenuBarIcon = argument("--icon") != nil
        settings.updateAppSettings(app)

        // Saved beforehand and picked up when the apps appear, the same way the real app works.
        for (name, bundleID) in names(for: scene) {
            settings.setVolume(for: bundleID, to: VolumeMapping.sliderToGain(level(of: name, in: scene)))
            settings.setMute(for: bundleID, to: name == "Podcasts")
        }
        return AudioEngine(
            permission: permission,
            settingsManager: settings,
            autoEQProfileManager: autoEQ,
            processMonitor: DemoProcessMonitor(names: names(for: scene), isShared: scene == .sharing),
            tapFactory: { app, uids, _ in DemoTap(app: app, deviceUIDs: uids) }
        )
    }

    private static func level(of name: String, in scene: Scene) -> Double {
        switch name {
        case "Music": 0.45
        case "Safari": 0.8
        case "Discord": scene == .sharing ? 0.6 : 1
        case "Podcasts": 0.7
        default: 0.3
        }
    }

    private static func names(for scene: Scene) -> [(String, String)] {
        if scene == .empty { return [] }
        var names = [
            ("Music", "com.apple.Music"), ("Safari", "com.apple.Safari"),
            ("Discord", "com.hnc.Discord"), ("Podcasts", "com.apple.podcasts"),
        ]
        if scene == .many {
            names += (1...14).map { ("App number \($0) with a rather long name", "com.example.app\($0)") }
        }
        return names
    }

    static func openPanelIfRequested(_ controller: PanelController) {
        guard scene != nil, let screen = NSScreen.main else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: DemoBackdrop(isLight: isLight))
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        backdrop = window
        if waitsForControlCenter { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { controller.open() }
    }
}

@Observable
@MainActor
private final class DemoProcessMonitor: AudioProcessMonitoring {
    private(set) var activeApps: [AudioApp] = []
    var onAppsChanged: (([AudioApp]) -> Void)?
    let isScreenSoundCaptured: Bool
    var onScreenSoundCaptureChanged: (() -> Void)?
    private let names: [(String, String)]

    init(names: [(String, String)], isShared: Bool) {
        self.names = names
        isScreenSoundCaptured = isShared
    }

    func start() {
        activeApps = names.enumerated().map { index, app in
            AudioApp(id: pid_t(90_000 + index), processObjectIDs: [], name: app.0,
                     icon: NSImage(), bundleID: app.1)
        }
        onAppsChanged?(activeApps)
    }

    func stop() {}
}

@MainActor
private final class DemoTap: ProcessTapControlling {
    let app: AudioApp
    var volume: Float = 1
    var isMuted = false
    var currentDeviceVolume: Float = 1
    var isDeviceMuted = false
    let audioLevel: Float = 0
    private(set) var currentDeviceUIDs: [String]
    var currentDeviceUID: String? { currentDeviceUIDs.first }
    let tapSourceDeviceUID: String? = nil

    init(app: AudioApp, deviceUIDs: [String]) {
        self.app = app
        currentDeviceUIDs = deviceUIDs
    }

    func activate(initial: TapInitialState) throws {}
    func invalidate() {}
    func updateEQSettings(_ settings: EQSettings) {}
    func updateAutoEQProfile(_ profile: AutoEQProfile?) {}
    func setAutoEQPreampEnabled(_ enabled: Bool) {}
    func updateLoudnessCompensation(volume: Float, enabled: Bool) {}
    func updateLoudnessEqualization(_ settings: LoudnessEqualizerSettings) {}
    func switchDevice(to newDeviceUID: String, preferredTapSourceDeviceUID: String?, sourceDeviceDead: Bool) async throws {
        currentDeviceUIDs = [newDeviceUID]
    }
    func updateDevices(to newDeviceUIDs: [String], preferredTapSourceDeviceUID: String?, sourceDeviceDead: Bool) async throws {
        currentDeviceUIDs = newDeviceUIDs
    }
    func hasRecentAudioCallback(within seconds: Double) -> Bool { true }
    func isHealthCheckEligible(minActiveSeconds: Double) -> Bool { false }
}

/// Stripes and strong colours, so it is obvious whether the glass really shows what is behind it.
private struct DemoBackdrop: View {
    let isLight: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: isLight ? [.white, .cyan.opacity(0.5)] : [Color(red: 0.05, green: 0.18, blue: 0.42), Color(red: 0.12, green: 0.56, blue: 0.72)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            ForEach(0..<9) { index in
                Capsule()
                    .fill([Color.orange, .pink, .purple, .blue, .yellow][index % 5].gradient)
                    .frame(width: 2400, height: 46)
                    .rotationEffect(.degrees(-24))
                    .offset(y: CGFloat(index) * 130 - 420)
            }
        }
        .ignoresSafeArea()
    }
}
#endif
