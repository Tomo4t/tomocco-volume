// FineTune/Views/Panel/PanelSlider.swift
import AppKit
import SwiftUI

/// Looks like the sliders in Control Center: a plain bar, with macOS's own (glass) knob showing up
/// while the pointer is on it.
///
/// Holds the dragged value locally while the hand is on it. Hardware volume is written to the
/// device and read back a moment later, and showing that late value would make the knob jitter.
struct PanelSlider: View {
    let label: String
    let value: Double
    let isDimmed: Bool
    let onChange: (Double) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var held: Double?
    @State private var isDragging = false
    @State private var isHovered = false
    @State private var releaseTask: Task<Void, Never>?

    private static let knobWidth: CGFloat = 20
    private var ink: Color { colorScheme == .dark ? .white : .black.opacity(0.8) }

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
        let shown = held ?? value
        let showsKnob = isHovered || isDragging
        GeometryReader { geometry in
            let width = geometry.size.width
            // Without the knob the bar runs edge to edge; with it, it ends under the knob's middle.
            let end = showsKnob ? Self.knobWidth / 2 + shown * (width - Self.knobWidth) : shown * width
            ZStack(alignment: .leading) {
                // Plain colours: on glass, `.primary` is mixed with what is behind and turns grey.
                Capsule().fill(ink.opacity(0.22)).frame(height: 4)
                Capsule().fill(ink).frame(width: shown > 0.001 ? max(4, end) : 0, height: 4)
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
                .tint(.clear)
                .opacity(showsKnob ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 20)
        .opacity(isDimmed ? 0.45 : 1)
        .background(HoverSensor { isHovered = $0 })
        .scrollWheelStep(binding, in: 0...1)
        .animation(.smooth(duration: 0.2), value: showsKnob)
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

/// Beside Control Center the panel does not have the keyboard, and SwiftUI's own `onHover` only
/// works in the window that has.
private struct HoverSensor: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> SensorView { SensorView() }
    func updateNSView(_ view: SensorView, context: Context) { view.onChange = onChange }

    final class SensorView: NSView {
        var onChange: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
