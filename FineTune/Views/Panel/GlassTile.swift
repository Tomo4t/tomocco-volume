// FineTune/Views/Panel/GlassTile.swift
import SwiftUI

/// The surface each block of the panel sits on: Apple's Liquid Glass on macOS 26 and later,
/// a frosted panel with a hairline edge before that.
struct GlassTile: ViewModifier {
    var cornerRadius: CGFloat = 26

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            // Clear glass turns grey and muddy in light mode.
            content.glassEffect(colorScheme == .dark ? .clear : .regular, in: shape)
        } else {
            content
                .background(VisualEffectBackground(material: .hudWindow).clipShape(shape))
                .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}

/// Lets neighbouring glass tiles sample the same backdrop, which Apple asks for when several
/// glass shapes sit close together. Does nothing before macOS 26.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func glassTile(cornerRadius: CGFloat = 26) -> some View {
        modifier(GlassTile(cornerRadius: cornerRadius))
    }
}
