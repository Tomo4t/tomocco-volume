// FineTuneTests/UnchangedAppPassthroughTests.swift
//
// An app must stay on normal macOS audio until the person changes something about it. A rerouted
// app reaches a screen share twice, and a rerouted call app lets people hear themselves.

import Testing
import Foundation
import AppKit
import AudioToolbox
@testable import FineTune

@MainActor
private final class Taps {
    var made: [RecordingProcessTapController] = []
}

@MainActor
private final class SharingProcessMonitor: AudioProcessMonitoring {
    var activeApps: [AudioApp] = []
    var onAppsChanged: (([AudioApp]) -> Void)?
    var isScreenSoundCaptured = false { didSet { onScreenSoundCaptureChanged?() } }
    var onScreenSoundCaptureChanged: (() -> Void)?
    func start() {}
    func stop() {}
}

private struct TestSetup {
    let engine: AudioEngine
    let settings: SettingsManager
    let app: AudioApp
    let taps: Taps
    let processes: SharingProcessMonitor
}

@MainActor
private func makeEngine(bundleID: String) -> TestSetup {
    let settings = SettingsManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let devices = MockAudioDeviceMonitor()
    let device = AudioDevice(id: AudioDeviceID(99), uid: "uid-test", name: "Test Output", icon: nil, supportsAutoEQ: false)
    devices.addOutputDevice(device)
    let volume = MockDeviceVolumeProviding(deviceMonitor: devices)
    volume.defaultDeviceID = device.id
    volume.defaultDeviceUID = device.uid

    let app = AudioApp(id: 4242, processObjectIDs: [], name: "App", icon: NSImage(), bundleID: bundleID)
    let processes = SharingProcessMonitor()
    processes.activeApps = [app]
    let permission = AudioRecordingPermission()
    permission.status = .authorized
    let taps = Taps()

    let engine = AudioEngine(
        permission: permission,
        settingsManager: settings,
        autoEQProfileManager: AutoEQProfileManager(),
        deviceProvider: devices,
        processMonitor: processes,
        deviceVolumeMonitor: volume,
        tapFactory: { app, uids, _ in
            let tap = RecordingProcessTapController(app: app, deviceUIDs: uids)
            taps.made.append(tap)
            return tap
        },
        startMonitorsAutomatically: false
    )
    return TestSetup(engine: engine, settings: settings, app: app, taps: taps, processes: processes)
}

/// The hand-back is delayed on purpose, and the test run keeps the main thread busy, so wait for
/// it instead of guessing how long it takes.
@MainActor
private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(100))
    }
    return condition()
}

@Suite("Unchanged apps stay on macOS audio")
@MainActor
struct UnchangedAppPassthroughTests {

    @Test("Recognises Discord builds and other call apps", arguments: [
        "com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary",
        "us.zoom.xos", "com.microsoft.teams2", "com.apple.FaceTime",
    ])
    func recognisesCallApps(bundleID: String) {
        #expect(CallApps.contains(bundleID))
    }

    @Test("Does not catch ordinary apps", arguments: ["com.spotify.client", "com.google.Chrome", "com.mojang.minecraftlauncher"])
    func ignoresOrdinaryApps(bundleID: String) {
        #expect(!CallApps.contains(bundleID))
        #expect(!CallApps.contains(nil))
    }

    @Test("An app at 100% is not rerouted", arguments: ["com.hnc.Discord", "com.spotify.client"])
    func untouchedAppHasNoTap(bundleID: String) {
        let it = makeEngine(bundleID: bundleID)
        it.engine.applyPersistedSettings()
        #expect(it.taps.made.isEmpty)
    }

    @Test("A turned-down app is doubled only during a share, and not when muted")
    func doubling() {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.setVolume(for: it.app, to: 0.25)
        #expect(!it.engine.isDoubledInScreenShare(it.app))
        it.processes.isScreenSoundCaptured = true
        #expect(it.engine.isDoubledInScreenShare(it.app))
        it.engine.setMute(for: it.app, to: true)
        #expect(!it.engine.isDoubledInScreenShare(it.app))
    }

    @Test("Full volume while sharing: hands the app back during the share, takes it again after")
    func stepsAsideWhileSharing() async throws {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.setVolume(for: it.app, to: 0.25)
        it.engine.setFullVolumeWhileSharing(true)
        #expect(it.taps.made.count == 1)

        it.processes.isScreenSoundCaptured = true
        #expect(await eventually { it.taps.made.last?.events.last == .invalidate })
        #expect(!it.engine.isDoubledInScreenShare(it.app))

        it.processes.isScreenSoundCaptured = false
        #expect(it.taps.made.count == 2)
        #expect(abs((it.taps.made.last?.volume ?? 0) - 0.25) < 1e-6)
    }

    @Test("Without that setting, volumes stay as they are during a share")
    func keepsVolumesByDefault() async throws {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.setVolume(for: it.app, to: 0.25)
        it.processes.isScreenSoundCaptured = true
        try await Task.sleep(for: .milliseconds(900))
        #expect(it.taps.made.count == 1)
        #expect(it.taps.made.last?.events.contains(.invalidate) == false)
        withExtendedLifetime(it.engine) {}
    }

    @Test("Loudness settings still reach ordinary apps, but not call apps")
    func loudnessReachesOrdinaryApps() {
        for (bundleID, expected) in [("com.spotify.client", 1), ("com.hnc.Discord", 0)] {
            let it = makeEngine(bundleID: bundleID)
            it.engine.applyPersistedSettings()
            var s = it.settings.appSettings
            s.loudnessEqualizationEnabled = true
            it.settings.updateAppSettings(s)
            it.engine.setLoudnessEqualizationEnabled(true)
            #expect(it.taps.made.count == expected)
        }
    }

    @Test("An ignored app is never rerouted")
    func ignoredAppStaysAlone() {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.ignoreApp(it.app)
        it.engine.setLoudnessCompensationEnabled(true)
        #expect(it.taps.made.isEmpty)
    }

    @Test("Turning an app down reroutes it, back to 100% hands it back", arguments: ["com.hnc.Discord", "com.spotify.client"])
    func volumeRoundTrip(bundleID: String) async throws {
        let discord = makeEngine(bundleID: bundleID)
        discord.engine.applyPersistedSettings()

        discord.engine.setVolume(for: discord.app, to: 0.25)
        let tap = try #require(discord.taps.made.last)
        #expect(abs(tap.volume - 0.25) < 1e-6)

        discord.engine.setVolume(for: discord.app, to: 1.0)
        #expect(await eventually { tap.events.last == .invalidate })
        withExtendedLifetime(discord.engine) {}
    }

    @Test("Muting Discord works even though it had no tap")
    func muteCreatesTap() throws {
        let discord = makeEngine(bundleID: "com.hnc.Discord")
        discord.engine.applyPersistedSettings()
        discord.engine.setMute(for: discord.app, to: true)
        let tap = try #require(discord.taps.made.last)
        #expect(tap.isMuted)
    }

    @Test("Equalizer settings are saved and reach the new tap")
    func equalizerCreatesTap() throws {
        let discord = makeEngine(bundleID: "com.hnc.Discord")
        discord.engine.applyPersistedSettings()
        discord.engine.setEQSettings(EQPreset.vocalClarity.settings, for: discord.app)
        #expect(discord.settings.getEQSettings(for: discord.app.persistenceIdentifier) == EQPreset.vocalClarity.settings)
        #expect(discord.taps.made.count == 1)
    }

    @Test("A saved Discord volume is still applied at launch")
    func savedVolumeIsApplied() throws {
        let discord = makeEngine(bundleID: "com.hnc.Discord")
        discord.settings.setVolume(for: discord.app.persistenceIdentifier, to: 0.5)
        discord.engine.applyPersistedSettings()
        let tap = try #require(discord.taps.made.last)
        #expect(abs(tap.volume - 0.5) < 1e-6)
    }

    @Test("A tap that only delivers zeros is rebuilt, with growing pauses, until sound is back")
    func deadTapIsRebuilt() async throws {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.setVolume(for: it.app, to: 0.25)
        let start = Date()

        it.taps.made.last?.silence = TapSilence(seconds: 0.4, hasHeardSound: true)
        await it.engine.reviveDeadTaps(now: start)
        #expect(it.taps.made.count == 1, "playing normally")

        it.taps.made.last?.silence = TapSilence(seconds: 2, hasHeardSound: true)
        await it.engine.reviveDeadTaps(now: start)
        #expect(it.taps.made.count == 2, "went dead")
        #expect(abs((it.taps.made.last?.volume ?? 0) - 0.25) < 1e-6)

        it.taps.made.last?.silence = TapSilence(seconds: 2, hasHeardSound: false)
        await it.engine.reviveDeadTaps(now: start.addingTimeInterval(2))
        #expect(it.taps.made.count == 2, "too soon to try again")
        await it.engine.reviveDeadTaps(now: start.addingTimeInterval(4))
        #expect(it.taps.made.count == 3)

        it.taps.made.last?.silence = TapSilence(seconds: 5, hasHeardSound: false)
        await it.engine.reviveDeadTaps(now: start.addingTimeInterval(8))
        #expect(it.taps.made.count == 3, "the pause has doubled")

        it.taps.made.last?.silence = TapSilence(seconds: 0.1, hasHeardSound: true)
        await it.engine.reviveDeadTaps(now: start.addingTimeInterval(9))
        it.taps.made.last?.silence = TapSilence(seconds: 2, hasHeardSound: true)
        await it.engine.reviveDeadTaps(now: start.addingTimeInterval(11))
        #expect(it.taps.made.count == 4, "sound came back in between, so no waiting")
    }

    @Test("A muted app is left alone, its silence is wanted")
    func mutedTapIsNotRebuilt() async {
        let it = makeEngine(bundleID: "com.spotify.client")
        it.engine.applyPersistedSettings()
        it.engine.setMute(for: it.app, to: true)
        it.taps.made.last?.silence = TapSilence(seconds: 30, hasHeardSound: false)
        await it.engine.reviveDeadTaps()
        #expect(it.taps.made.count == 1)
    }

    /// Only the stand-in: the icon service may never answer on a build server.
    @Test("An app's own icon file can be read without the icon service")
    func fileIconLoads() async throws {
        let image = try #require(await AppIconLoader.fileIcon(pid: nil, bundleID: "com.apple.finder"))
        #expect(image.size.width == 34)
        #expect(await AppIconLoader.fileIcon(pid: nil, bundleID: "com.example.not-installed") == nil)
    }

    @Test("A helper app inside another app belongs to that app")
    func helperBelongsToItsApp() {
        func outer(_ path: String) -> String? { AudioProcessMonitor.outermostApp(containing: URL(fileURLWithPath: path))?.path }
        #expect(outer("/Applications/Discord.app/Contents/Frameworks/Discord Helper (Renderer).app") == "/Applications/Discord.app")
        #expect(outer("/Applications/A.app/Contents/B.app/Contents/C.app") == "/Applications/A.app")
        #expect(outer("/Applications/Discord.app") == nil)
    }
}
