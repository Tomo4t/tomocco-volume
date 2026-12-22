// FineTune/Views/Panel/GlassPanel.swift
import AppKit

/// Borderless panel that can take keyboard focus without activating the app, so opening it
/// never pulls the person out of what they are doing.
final class GlassPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    /// The see-through border may reach past the edge of the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // Glass loses its bright edge and gets blurrier in windows that are not in use. Control Center
    // always counts as in use, and beside it this panel has to as well. Private, and simply never
    // asked if a macOS update drops them.
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func _hasMainAppearance() -> Bool { true }

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        // Stationary, like Control Center, so it also shows while the windows are moved aside to
        // reveal the desktop.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        alphaValue = 0
    }

    // MARK: - Opening and closing

    /// Fades and grows from `scale` around `anchor` (from the top left, 0 to 1), or back into it.
    /// Picks up from wherever an unfinished animation is, so changing direction never jumps.
    func animate(open: Bool, scale: CGFloat, anchor: CGPoint, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = open ? duration * 0.6 : duration
            context.timingFunction = CAMediaTimingFunction(name: open ? .easeOut : .easeIn)
            animator().alphaValue = open ? 1 : 0
        }

        guard let view = contentView, let layer = view.layer else { return }
        let size = view.bounds.size
        let isFlipped = layer.superlayer?.contentsAreFlipped() ?? false
        let x = anchor.x * size.width - layer.anchorPoint.x * size.width
        let yFromTop = isFlipped ? anchor.y : 1 - anchor.y
        let y = yFromTop * size.height - layer.anchorPoint.y * size.height
        var small = CATransform3DMakeTranslation(x, y, 0)
        small = CATransform3DScale(small, scale, scale, 1)
        small = CATransform3DTranslate(small, -x, -y, 0)

        let isMidway = layer.animation(forKey: "open") != nil
        let current = isMidway ? layer.presentation()?.transform : nil
        let animation: CABasicAnimation
        if open {
            animation = CASpringAnimation(perceptualDuration: duration, bounce: 0.15)
            animation.duration = (animation as? CASpringAnimation)?.settlingDuration ?? duration
        } else {
            animation = CABasicAnimation()
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
        }
        animation.keyPath = "transform"
        animation.fromValue = current ?? (open ? small : CATransform3DIdentity)
        animation.toValue = open ? CATransform3DIdentity : small
        layer.add(animation, forKey: "open")
    }
}
