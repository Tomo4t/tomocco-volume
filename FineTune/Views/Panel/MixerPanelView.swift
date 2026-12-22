// FineTune/Views/Panel/MixerPanelView.swift
import AppKit
import AudioToolbox
import SwiftUI

/// Open/closed state shared between the window controller and the view, so opening and closing
/// are animated by SwiftUI while the window itself never moves or resizes.
@Observable
@MainActor
final class PanelModel {
    var isOpen = false
    /// Where the menu bar icon sits above the panel. The panel grows out of this point.
    var anchor: UnitPoint = .top
    /// Opened together with Control Center, as one more column of it.
    var isBesideControlCenter = false
    /// Tallest the panel may get on this screen.
    var maxHeight: CGFloat = 700
}

struct MixerPanelView: View {
    static let width = ControlCenterWatcher.columnWidth
    static let margin: CGFloat = 18

    let model: PanelModel
    let audioEngine: AudioEngine
    let onOpenSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var closedScale: CGFloat { reduceMotion ? 1 : model.isBesideControlCenter ? 0.92 : 0.35 }

    var body: some View {
        VStack(spacing: 0) {
            GlassGroup(spacing: 6) {
                VStack(spacing: ControlCenterWatcher.columnGap) {
                    // Control Center already has the Mac's own volume.
                    if !model.isBesideControlCenter {
                        SoundTile(audioEngine: audioEngine)
                    }
                    AppTiles(
                        audioEngine: audioEngine,
                        maxHeight: model.maxHeight - (model.isBesideControlCenter ? 0 : 76),
                        onOpenSettings: onOpenSettings
                    )
                }
            }
            .frame(width: Self.width)
            .padding(.horizontal, Self.margin)
            .scaleEffect(model.isOpen ? 1 : closedScale, anchor: model.anchor)
            .opacity(model.isOpen ? 1 : 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(
            model.isOpen ? .spring(response: 0.36, dampingFraction: 0.82) : .easeIn(duration: PanelController.closeDuration),
            value: model.isOpen
        )
    }
}

// MARK: - The Mac's own volume

private struct SoundTile: View {
    let audioEngine: AudioEngine

    private var monitor: any DeviceVolumeProviding { audioEngine.deviceVolumeMonitor }

    var body: some View {
        let id = monitor.defaultDeviceID
        let tier = monitor.outputVolumeBackend(for: id)
        let volume = VolumeMapping.sliderFraction(forSystemGain: monitor.volumes[id] ?? 0, tier: tier)
        let isMuted = monitor.muteStates[id] ?? false

        if let device = audioEngine.outputDevices.first(where: { $0.id == id }) {
            MixerTile(
                title: device.name,
                volume: volume,
                isMuted: isMuted,
                onVolumeChange: { fraction in
                    if isMuted && fraction > 0.001 { monitor.setMute(for: id, to: false) }
                    monitor.setVolume(for: id, to: VolumeMapping.systemGain(forSliderFraction: fraction, tier: tier))
                },
                onToggleMute: { monitor.setMute(for: id, to: !isMuted) },
                icon: { SpeakerIcon(volume: volume, isMuted: isMuted) }
            )
            .contextMenu {
                Section("Play sound through") {
                    ForEach(audioEngine.prioritySortedOutputDevices) { output in
                        Toggle(output.name, isOn: Binding(
                            get: { output.id == id },
                            set: { _ in _ = audioEngine.setDefaultOutputDevice(output.id) }
                        ))
                    }
                }
            }
        } else {
            PanelMessage(symbol: "speaker.slash", text: "No sound output found").panelTile()
        }
    }
}

// MARK: - Apps

private struct AppTiles: View {
    let audioEngine: AudioEngine
    let maxHeight: CGFloat
    let onOpenSettings: () -> Void

    private static let pitch: CGFloat = 64 + ControlCenterWatcher.columnGap

    var body: some View {
        let apps = audioEngine.displayableApps
        let isAllowed = audioEngine.permission.status == .authorized
        let fitting = max(2, Int(maxHeight / Self.pitch))

        Group {
            if !isAllowed {
                PermissionMessage(permission: audioEngine.permission)
                    .panelTile()
                    .contextMenu { GeneralMenu(audioEngine: audioEngine, onOpenSettings: onOpenSettings) }
            } else if apps.isEmpty {
                PanelMessage(symbol: "music.note", text: "Apps show up here when they play sound")
                    .panelTile()
                    .contextMenu { GeneralMenu(audioEngine: audioEngine, onOpenSettings: onOpenSettings) }
            } else if apps.count > fitting {
                ScrollView {
                    tiles(apps)
                }
                .scrollIndicators(.never)
                .frame(height: CGFloat(fitting) * Self.pitch - Self.pitch / 3)
            } else {
                tiles(apps)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showsSharing(apps))
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: apps.map(\.id))
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: isAllowed)
    }

    /// Only worth showing during a screen share, and only if it makes a difference right now.
    private func showsSharing(_ apps: [DisplayableApp]) -> Bool {
        audioEngine.isSteppingAside || apps.contains { item in
            guard case .active(let app) = item else { return false }
            return audioEngine.isDoubledInScreenShare(app)
        }
    }

    private func tiles(_ apps: [DisplayableApp]) -> some View {
        VStack(spacing: ControlCenterWatcher.columnGap) {
            ForEach(apps) { item in
                Group {
                    switch item {
                    case .active(let app):
                        ActiveAppRow(app: app, audioEngine: audioEngine, onOpenSettings: onOpenSettings)
                    case .pinnedInactive(let info):
                        IdleAppRow(info: info, audioEngine: audioEngine, onOpenSettings: onOpenSettings)
                    }
                }
                .transition(.opacity)
            }
            if showsSharing(apps) {
                SharingSwitch(audioEngine: audioEngine)
                    .panelTile()
                    .transition(.opacity)
            }
        }
    }
}

private struct ActiveAppRow: View {
    let app: AudioApp
    let audioEngine: AudioEngine
    let onOpenSettings: () -> Void

    var body: some View {
        let isMuted = audioEngine.getMute(for: app)
        let isEchoing = CallApps.contains(app.bundleID) && audioEngine.isDoubledInScreenShare(app)
        MixerTile(
            title: app.name,
            volume: VolumeMapping.gainToSlider(audioEngine.getVolume(for: app)),
            isMuted: isMuted,
            note: isEchoing ? "Your friends can hear themselves. Set this to 100% to stop it." : nil,
            onVolumeChange: { fraction in
                if isMuted && fraction > 0.001 { audioEngine.setMute(for: app, to: false) }
                audioEngine.setVolume(for: app, to: VolumeMapping.sliderToGain(fraction))
            },
            onToggleMute: { audioEngine.setMute(for: app, to: !isMuted) },
            icon: { AppIcon(key: app.persistenceIdentifier, pid: app.id, bundleID: app.bundleID, isMuted: isMuted) }
        )
        .contextMenu {
            AppMenu(app: app, audioEngine: audioEngine)
            Divider()
            GeneralMenu(audioEngine: audioEngine, onOpenSettings: onOpenSettings)
        }
    }
}

/// Shown at the bottom of the list while the screen is shared and some app is turned down.
/// macOS sends the original sound along with our copy, so it is one or the other: the person
/// keeps their volumes, or their friends hear everything once.
private struct SharingSwitch: View {
    let audioEngine: AudioEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: Binding(
                get: { audioEngine.settingsManager.appSettings.fullVolumeWhileSharing },
                set: { audioEngine.setFullVolumeWhileSharing($0) }
            )) {
                Text("Full volume while sharing")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Text(audioEngine.isSteppingAside
                ? "Your friends hear every app once. Your own volumes come back when you stop sharing."
                : "Your friends hear turned-down apps twice. Turn this on to fix it. Apps get louder for you.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// An app the person chose to keep in the list while it is silent.
private struct IdleAppRow: View {
    let info: PinnedAppInfo
    let audioEngine: AudioEngine
    let onOpenSettings: () -> Void

    var body: some View {
        let id = info.persistenceIdentifier
        let isMuted = audioEngine.getMuteForInactive(identifier: id)
        MixerTile(
            title: info.displayName,
            volume: VolumeMapping.gainToSlider(audioEngine.getVolumeForInactive(identifier: id)),
            isMuted: isMuted,
            onVolumeChange: { fraction in
                if isMuted && fraction > 0.001 { audioEngine.setMuteForInactive(identifier: id, to: false) }
                audioEngine.setVolumeForInactive(identifier: id, to: VolumeMapping.sliderToGain(fraction))
            },
            onToggleMute: { audioEngine.setMuteForInactive(identifier: id, to: !isMuted) },
            icon: { AppIcon(key: id, bundleID: info.bundleID, isMuted: isMuted) }
        )
        .opacity(0.6)
        .contextMenu {
            Button("Remove from List") { audioEngine.unpinApp(id) }
            Divider()
            GeneralMenu(audioEngine: audioEngine, onOpenSettings: onOpenSettings)
        }
    }
}

/// Everything that is not volume or mute lives here, out of the way.
private struct AppMenu: View {
    let app: AudioApp
    let audioEngine: AudioEngine

    var body: some View {
        Picker("Boost", selection: Binding(
            get: { audioEngine.getBoost(for: app) },
            set: { audioEngine.setBoost(for: app, to: $0) }
        )) {
            Text("Off").tag(BoostLevel.x1)
            Text("2x").tag(BoostLevel.x2)
            Text("3x").tag(BoostLevel.x3)
            Text("4x").tag(BoostLevel.x4)
        }

        Picker("Play Through", selection: Binding<String?>(
            get: { audioEngine.isFollowingDefault(for: app) ? nil : audioEngine.getDeviceUID(for: app) },
            set: { audioEngine.setDevice(for: app, deviceUID: $0) }
        )) {
            Text("Same as Mac").tag(String?.none)
            Divider()
            ForEach(audioEngine.prioritySortedOutputDevices) { device in
                Text(device.name).tag(Optional(device.uid))
            }
        }

        Picker("Equalizer", selection: Binding<EQPreset?>(
            get: { currentPreset },
            set: { preset in
                guard let preset else { return }
                audioEngine.setEQSettings(preset.settings, for: app)
            }
        )) {
            Text("Off").tag(Optional(EQPreset.flat))
            ForEach(EQPreset.Category.allCases) { category in
                Section(category.rawValue) {
                    ForEach(EQPreset.presets(for: category).filter { $0 != .flat }) { preset in
                        Text(preset.name).tag(Optional(preset))
                    }
                }
            }
        }

        Divider()

        Toggle("Keep in List", isOn: Binding(
            get: { audioEngine.isPinned(app) },
            set: { $0 ? audioEngine.pinApp(app) : audioEngine.unpinApp(app.persistenceIdentifier) }
        ))
        Button("Reset") { reset() }
        Button("Don't Control This App") { audioEngine.ignoreApp(app) }
    }

    private var currentPreset: EQPreset? {
        let current = audioEngine.getEQSettings(for: app)
        guard current.isEnabled else { return .flat }
        return EQPreset.allCases.first { $0.settings.bandGains == current.bandGains }
    }

    private func reset() {
        audioEngine.setMute(for: app, to: false)
        audioEngine.setBoost(for: app, to: .x1)
        audioEngine.setEQSettings(.flat, for: app)
        audioEngine.setDevice(for: app, deviceUID: nil)
        audioEngine.setVolume(for: app, to: 1)
    }
}

/// What the menu bar icon would offer, for when it is hidden.
private struct GeneralMenu: View {
    let audioEngine: AudioEngine
    let onOpenSettings: () -> Void

    var body: some View {
        let ignored = audioEngine.settingsManager.getIgnoredAppInfo()
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        if !ignored.isEmpty {
            Menu("Control Again") {
                ForEach(ignored, id: \.persistenceIdentifier) { info in
                    Button(info.displayName) { audioEngine.unignoreApp(info.persistenceIdentifier) }
                }
            }
        }
        Toggle("Launch at Login", isOn: Binding(
            get: { audioEngine.settingsManager.appSettings.launchAtLogin },
            set: { isOn in
                var appSettings = audioEngine.settingsManager.appSettings
                appSettings.launchAtLogin = isOn
                audioEngine.settingsManager.updateAppSettings(appSettings)
            }
        ))
        Button("\(PanelController.appName) Settings…", action: onOpenSettings)
        Button("Quit \(PanelController.appName)") { NSApp.terminate(nil) }
    }
}

// MARK: - Messages

private struct PanelMessage: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 22, height: 22)
            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.secondary)
    }
}

private struct PermissionMessage: View {
    let permission: AudioRecordingPermission

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("To change each app's volume, macOS needs you to allow Screen & System Audio Recording.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(permission.status == .denied ? "Open System Settings" : "Allow…") {
                if permission.status == .denied {
                    openPrivacySettings()
                } else {
                    permission.request()
                }
            }
        }
    }

    private func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }
}
