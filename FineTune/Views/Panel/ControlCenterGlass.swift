// FineTune/Views/Panel/ControlCenterGlass.swift
import AppKit
import SwiftUI

// Control Center does not use the glass that apps get. It has a preset of its own, and it blurs and
// darkens what is behind its tiles first. Both only exist as private parts of AppKit and Core
// Animation, so everything here is looked up at run time and falls back to Apple's public clear
// glass if a macOS update removes it. The numbers were measured against the real Control Center on
// macOS 26.7. It looks the same in light and dark mode.

/// The glass of one Control Center tile.
@available(macOS 26.0, *)
struct ControlCenterGlass: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> ControlCenterGlassView { ControlCenterGlassView() }

    func updateNSView(_ view: ControlCenterGlassView, context: Context) {
        if view.cornerRadius != cornerRadius { view.cornerRadius = cornerRadius }
        view.matchControlCenter()
    }
}

@available(macOS 26.0, *)
final class ControlCenterGlassView: NSGlassEffectView {
    private static let controlCenterVariant = 8
    private static let alwaysDark = 1

    init() {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        contentView = NSView()
        style = .clear
        if set("set_variant:", to: Self.controlCenterVariant) {
            set("set_adaptiveAppearance:", to: Self.alwaysDark)
        }
    }

    required init?(coder: NSCoder) { nil }

    /// Only decoration; clicks belong to what is on the tile.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        matchControlCenter()
        // The layers are made during the first layout and are there one turn later.
        DispatchQueue.main.async { [weak self] in self?.matchControlCenter() }
    }

    @discardableResult
    private func set(_ name: String, to value: Int) -> Bool {
        let selector = NSSelectorFromString(name)
        guard responds(to: selector), let method = method(for: selector) else { return false }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method, to: Setter.self)(self, selector, value)
        return true
    }

    /// The preset alone is a little paler than the real tiles.
    func matchControlCenter() {
        guard let backdrop = layer?.firstDescendant(named: "CABackdropLayer"),
              let filter = (backdrop.filters as? [NSObject])?.first(where: { $0.value(forKey: "name") as? String == "glassBackground" }),
              let keys = filter.perform(NSSelectorFromString("inputKeys"))?.takeUnretainedValue() as? [String] else { return }
        let look: [(String, Double)] = [
            ("inputFaceColorMatrixWhite", 0.8),
            ("inputFaceColorMatrixBlack", 0.124),
            ("inputFaceColorMatrixSaturation", 1.25),
        ]
        let fill = "inputFaceColorMatrixFillColor"
        guard keys.contains(fill), look.allSatisfy({ keys.contains($0.0) }) else { return }
        if look.allSatisfy({ (filter.value(forKey: $0.0) as? Double) == $0.1 }) { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (key, value) in look { backdrop.setValue(value, forKeyPath: "filters.glassBackground.\(key)") }
        backdrop.setValue(CGColor(red: 1, green: 1, blue: 1, alpha: 0), forKeyPath: "filters.glassBackground.\(fill)")
        CATransaction.commit()
    }
}

private extension CALayer {
    func firstDescendant(named name: String) -> CALayer? {
        if String(describing: type(of: self)) == name { return self }
        for layer in sublayers ?? [] {
            if let match = layer.firstDescendant(named: name) { return match }
        }
        return nil
    }
}

/// The soft blur around the tiles. Fades out over `fade`, towards all four sides.
struct ControlCenterBackdrop: NSViewRepresentable {
    let fade: NSEdgeInsets

    func makeNSView(context: Context) -> BackdropView { BackdropView(fade: fade) }
    func updateNSView(_ view: BackdropView, context: Context) {}

    final class BackdropView: NSView {
        private static let blurRadius = 4.0
        private static let darkening = 0.1

        private let blur: CALayer?
        private let shade = CALayer()
        private let fadeMask = CALayer()

        init(fade: NSEdgeInsets) {
            blur = Self.makeBlur()
            super.init(frame: .zero)
            wantsLayer = true
            let root = CALayer()
            layer = root
            shade.backgroundColor = CGColor(gray: 0, alpha: Self.darkening)
            if let image = Self.fadeImage(fade) {
                fadeMask.contents = image
                // Stretches the middle only, so the fade keeps its width whatever the size.
                let width = CGFloat(image.width), height = CGFloat(image.height)
                fadeMask.contentsCenter = CGRect(x: fade.left / width, y: fade.bottom / height, width: 1 / width, height: 1 / height)
            }
            root.mask = fadeMask
            if let blur { root.addSublayer(blur) }
            root.addSublayer(shade)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in [blur, shade, fadeMask] { layer?.frame = bounds }
            // People who switch transparency off get plain tiles without it.
            isHidden = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            CATransaction.commit()
        }

        private static func makeBlur() -> CALayer? {
            let make = NSSelectorFromString("filterWithName:")
            guard let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type,
                  let filterClass = NSClassFromString("CAFilter") as? NSObject.Type, filterClass.responds(to: make),
                  let filter = filterClass.perform(make, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject else { return nil }
            filter.setValue(blurRadius, forKey: "inputRadius")
            filter.setValue(true, forKey: "inputNormalizeEdges")
            let layer = layerClass.init()
            // Look at what is behind the window, not only at what is in it.
            layer.setValue(true, forKey: "windowServerAware")
            layer.filters = [filter]
            return layer
        }

        /// White in the middle, fading to nothing at the edges.
        private static func fadeImage(_ fade: NSEdgeInsets) -> CGImage? {
            let width = Int(fade.left + fade.right) + 1, height = Int(fade.top + fade.bottom) + 1
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            func ease(_ distance: CGFloat, _ length: CGFloat) -> CGFloat {
                let t = length > 0 ? min(max(distance / length, 0), 1) : 1
                return t * t * (3 - 2 * t)
            }
            for y in 0..<height {
                for x in 0..<width {
                    let across = min(ease(CGFloat(x) + 0.5, fade.left), ease(CGFloat(width - x) - 0.5, fade.right))
                    let down = min(ease(CGFloat(y) + 0.5, fade.top), ease(CGFloat(height - y) - 0.5, fade.bottom))
                    let value = UInt8((across * down * 255).rounded())
                    for channel in 0..<4 { pixels[(y * width + x) * 4 + channel] = value }
                }
            }
            return pixels.withUnsafeMutableBytes { buffer in
                CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )?.makeImage()
            }
        }
    }
}
