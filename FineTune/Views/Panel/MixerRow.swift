// FineTune/Views/Panel/MixerRow.swift
import AppKit
import SwiftUI

/// One line of the mixer: icon (click to mute), name, percentage and slider.
struct MixerRow<Icon: View>: View {
    let title: String
    let volume: Double
    let isMuted: Bool
    var note: String?
    let onVolumeChange: (Double) -> Void
    let onToggleMute: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggleMute) {
                icon.frame(width: 34, height: 34)
            }
            .buttonStyle(PressableIconStyle())
            .accessibilityLabel(isMuted ? "Unmute \(title)" : "Mute \(title)")
            .help(isMuted ? "Unmute" : "Mute")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(isMuted ? "Muted" : "\(Int((volume * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                .font(.system(size: 13))

                PanelSlider(label: "\(title) volume", value: volume, isDimmed: isMuted, onChange: onVolumeChange)

                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .animation(.smooth(duration: 0.28), value: isMuted)
        .animation(.smooth(duration: 0.28), value: note)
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
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .grayscale(isMuted ? 1 : 0)
        .opacity(isMuted ? 0.45 : 1)
        .overlay {
            Image(systemName: "speaker.slash.fill")
                .font(.system(size: 14, weight: .semibold))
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

/// The round speaker button for the Mac's own volume.
struct SpeakerIcon: View {
    let volume: Double
    let isMuted: Bool

    var body: some View {
        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: isMuted ? 1 : volume)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
            .contentTransition(.symbolEffect(.replace))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Circle().fill(isMuted ? Color.primary.opacity(0.12) : Color.white))
    }
}
