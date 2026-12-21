// FineTune/Views/Panel/VolumeSlider.swift
import SwiftUI

/// Native slider, so macOS 26 draws its own glass knob.
///
/// Holds the dragged value locally while the hand is on it. Hardware volume is written to the
/// device and read back a moment later, and showing that late value would make the knob jitter.
struct VolumeSlider: View {
    let label: String
    let value: Double
    let isDimmed: Bool
    let onChange: (Double) -> Void

    @State private var held: Double?
    @State private var isDragging = false
    @State private var releaseTask: Task<Void, Never>?

    private var binding: Binding<Double> {
        Binding(
            get: { held ?? value },
            set: { newValue in
                held = newValue
                onChange(newValue)
                if !isDragging { releaseSoon() }
            }
        )
    }

    var body: some View {
        Slider(value: binding, in: 0...1) {
            Text(label)
        } onEditingChanged: { editing in
            isDragging = editing
            if editing {
                releaseTask?.cancel()
            } else {
                releaseSoon()
            }
        }
        .labelsHidden()
        .tint(.primary)
        .opacity(isDimmed ? 0.45 : 1)
        .scrollWheelStep(binding, in: 0...1)
        .animation(.smooth(duration: 0.25), value: value)
        .animation(.smooth(duration: 0.25), value: isDimmed)
    }

    /// Go back to following the real value once it has had time to catch up.
    private func releaseSoon() {
        releaseTask?.cancel()
        releaseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            held = nil
        }
    }
}
