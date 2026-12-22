// FineTune/Views/Panel/MixerRow.swift
import AppKit
import SwiftUI

/// One tile of the mixer, built like Display and Sound in Control Center: name on top, below it
/// the icon (click to mute) and the slider.
struct MixerTile<Icon: View>: View {
    let title: String
    let volume: Double
    let isMuted: Bool
    var note: String?
    let onVolumeChange: (Double) -> Void
    let onToggleMute: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(alignment: .leading, spacing: 4.5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(isMuted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 9) {
                Button(action: onToggleMute) {
                    icon.frame(width: 22, height: 22)
                }
                .buttonStyle(PressableIconStyle())
                .accessibilityLabel(isMuted ? "Unmute \(title)" : "Mute \(title)")
                .help(isMuted ? "Unmute" : "Mute")

                PanelSlider(label: "\(title) volume", value: volume, isDimmed: isMuted, onChange: onVolumeChange)
            }
            if let note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .panelTile()
        .animation(.smooth(duration: 0.28), value: isMuted)
        .animation(.smooth(duration: 0.28), value: note)
    }
}

extension View {
    /// Padding, size and glass of one tile. The same height as a slider tile in Control Center.
    func panelTile() -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.top, 7.5)
            .padding(.bottom, 9)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .contentShape(Rectangle())
            .glassTile()
    }
}

struct PressableIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// An app's own icon, greyed out with a small slash while it is muted.
struct AppIcon: View {
    /// Identifies the app for the icon cache.
    let key: String
    var pid: pid_t?
    let bundleID: String?
    let isMuted: Bool

    @State private var loaded: NSImage?

    var body: some View {
        let image = loaded ?? AppIconLoader.cached(key)
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .grayscale(isMuted ? 1 : 0)
        .opacity(isMuted ? 0.45 : 1)
        .overlay {
            Image(systemName: "speaker.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .opacity(isMuted ? 1 : 0)
        }
        .animation(.smooth(duration: 0.25), value: loaded == nil)
        .task(id: key) {
            loaded = AppIconLoader.cached(key)
            guard loaded == nil else { return }
            let standIn = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let icon = await AppIconLoader.fileIcon(pid: pid, bundleID: bundleID) else { return }
                if loaded == nil { loaded = icon }
            }
            let icon = await AppIconLoader.systemIcon(key, pid: pid, bundleID: bundleID)
            standIn.cancel()
            if let icon { loaded = icon }
        }
    }
}

/// The speaker symbol for the Mac's own volume.
struct SpeakerIcon: View {
    let volume: Double
    let isMuted: Bool

    var body: some View {
        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: isMuted ? 1 : volume)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isMuted ? .secondary : .primary)
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
