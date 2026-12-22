// FineTune/Views/Panel/GlassTile.swift
import SwiftUI

/// The surface each block of the panel sits on: Control Center's glass on macOS 26 and later, a
/// frosted panel with a hairline edge before that.
struct GlassTile: ViewModifier {
    var cornerRadius: CGFloat = 26

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content.background(ControlCenterGlass(cornerRadius: cornerRadius))
        } else {
            content
                .background(VisualEffectBackground(material: .hudWindow).clipShape(shape))
                .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}

extension View {
    func glassTile(cornerRadius: CGFloat = 26) -> some View {
        modifier(GlassTile(cornerRadius: cornerRadius))
    }
}
