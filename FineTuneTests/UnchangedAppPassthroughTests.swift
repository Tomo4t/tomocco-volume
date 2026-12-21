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
private func makeEngine(bundleID: String) -> (engine: AudioEngine, settings: SettingsManager, app: AudioApp, taps: Taps, device: AudioDevice) {
    let settings = SettingsManager(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let devices = MockAudioDeviceMonitor()
    let device = AudioDevice(id: AudioDeviceID(99), uid: "uid-test", name: "Test Output", icon: nil, supportsAutoEQ: false)
    devices.addOutputDevice(device)
    let volume = MockDeviceVolumeProviding(deviceMonitor: devices)
    volume.defaultDeviceID = device.id
    volume.defaultDeviceUID = device.uid

    let app = AudioApp(id: 4242, processObjectIDs: [], name: "App", icon: NSImage(), bundleID: bundleID)
    let processes = StubProcessMonitor()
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
    return (engine, settings, app, taps, device)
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
        #expect(!it.engine.mayEchoInScreenShare(it.app))
    }

    @Test("Only a call app that was turned down is flagged for echo")
    func echoFlag() {
        let music = makeEngine(bundleID: "com.spotify.client")
        music.engine.applyPersistedSettings()
        music.engine.setVolume(for: music.app, to: 0.25)
        #expect(!music.engine.mayEchoInScreenShare(music.app))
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
        #expect(discord.engine.mayEchoInScreenShare(discord.app) == CallApps.contains(bundleID))

        discord.engine.setVolume(for: discord.app, to: 1.0)
        #expect(!discord.engine.mayEchoInScreenShare(discord.app))
        try await Task.sleep(for: .milliseconds(1200))
        #expect(tap.events.last == .invalidate)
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
}
