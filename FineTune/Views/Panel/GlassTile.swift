// FineTune/Views/Panel/GlassTile.swift
import SwiftUI

/// The surface each block of the panel sits on: Control Center's glass on macOS 26 and later, a
/// frosted panel with a hairline edge before that.
struct GlassTile: ViewModifier {
    var cornerRadius: CGFloat = 26

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content.background {
                ControlCenterGlass(cornerRadius: cornerRadius)
                    // The preset's own edge is dimmer than on the real tiles.
                    .overlay { shape.strokeBorder(.white.opacity(0.4), lineWidth: 0.75) }
            }
        } else {
            content
                .background(VisualEffectBackground(material: .hudWindow).clipShape(shape))
                .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}

extension View {
    /// White on glass, in light mode too, in the two strengths Control Center uses for text.
    @ViewBuilder
    func controlCenterColors() -> some View {
        if #available(macOS 26.0, *) {
            foregroundStyle(Color.white, Color.white.opacity(0.75))
                .environment(\.colorScheme, .dark)
        } else {
            self
        }
    }

    func glassTile(cornerRadius: CGFloat = 26) -> some View {
        modifier(GlassTile(cornerRadius: cornerRadius))
    }
}
