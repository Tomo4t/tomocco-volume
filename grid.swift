import AppKit
setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.main!
let H = screen.frame.height

// The picture repeats every 304 x 76 points, like the tiles of Control Center, so every tile looks at the same thing.
final class Backdrop: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
        NSColor(red: 0.05, green: 0.14, blue: 0.19, alpha: 1).setFill(); bounds.fill()
        srand48(11)
        var blobs: [(NSRect, NSColor)] = []
        for _ in 0..<16 {
            let s = 10 + drand48() * 34
            blobs.append((NSRect(x: drand48() * 304, y: drand48() * 76, width: s, height: s * 0.8), NSColor(red: 0.45 + drand48() * 0.4, green: 0.4 + drand48() * 0.4, blue: 0.15 + drand48() * 0.3, alpha: 1)))
        }
        var x = CGFloat(1614 - 304 * 7)
        while x < 2300 { var y: CGFloat = 42 - 76 * 2
            while y < 1200 { for (b, c) in blobs { c.setFill(); NSBezierPath(ovalIn: b.offsetBy(dx: x, dy: y)).fill() }; y += 76 }
            x += 304 }
    }
}
let back = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
back.contentView = Backdrop(); back.ignoresMouseEvents = true; back.orderFrontRegardless()

let cls: AnyClass = NSClassFromString("NSGlassEffectView")!
for m in ["_variant", "_subvariant", "_subduedState", "_interactionState", "_contentLensing", "_scrimState", "_adaptiveAppearance", "_useReducedShadowRadius"] {
    let g = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: 292, height: 64))
    if let me = class_getInstanceMethod(cls, NSSelectorFromString(m)) { print(m, String(cString: method_getTypeEncoding(me)!), g.value(forKey: m) ?? "nil") }
}
func call(_ o: NSObject, _ name: String, _ v: Int) {
    let s = NSSelectorFromString("set_\(name):")
    typealias F = @convention(c) (AnyObject, Selector, Int) -> Void
    unsafeBitCast(o.method(for: s), to: F.self)(o, s, v)
}
final class Flipped: NSView { override var isFlipped: Bool { true } }
struct T { var v = 8; var dark = true; var set: [(String, Int)] = [] }
let tweaks: [[(String, Int)]] = [[], [("subduedState", 0)], [("subduedState", 1)], [("subduedState", 2)], [("interactionState", 1)], [("interactionState", 2)], [("contentLensing", 1)], [("contentLensing", 2)], [("scrimState", 1)], [("scrimState", 2)], [("adaptiveAppearance", 0)], [("adaptiveAppearance", 1)], [("adaptiveAppearance", 2)]]
// Tells its views that it is the active window, without taking the keyboard.
final class ActivePanel: NSPanel {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func _hasMainAppearance() -> Bool { true }
}
let columns: [[T]] = [
    tweaks.map { T(v: 8, dark: true, set: $0) },
    (0..<13).map { T(v: $0) },
    (13..<24).map { T(v: $0) },
    (0..<13).map { T(v: $0, dark: false) },
    (0..<13).map { T(v: $0) },
]
var keep: [NSPanel] = []
for (i, col) in columns.enumerated() {
    let x = 1310 - 304 * CGFloat(i)
    let P = i == 4 ? NSPanel.self : ActivePanel.self
    let p = P.init(contentRect: NSRect(x: x - 5, y: 0, width: 302, height: H - 37), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false
    let root = Flipped(frame: NSRect(x: 0, y: 0, width: 302, height: H - 37)); root.wantsLayer = true
    for (j, t) in col.enumerated() {
        let g = NSGlassEffectView(frame: NSRect(x: 5, y: 5 + 76 * CGFloat(j), width: 292, height: 64))
        g.cornerRadius = 26; call(g, "variant", t.v); g.appearance = NSAppearance(named: t.dark ? .darkAqua : .aqua)
        g.contentView = NSView()
        t.set.forEach { call(g, $0.0, $0.1) }
        root.addSubview(g)
    }
    p.contentView = root; p.orderFrontRegardless(); keep.append(p)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    func describe(_ g: NSView, _ title: String) {
        print("====", title)
        func walk(_ l: CALayer, _ path: String) {
            let here = path + "/" + String(describing: type(of: l))
            print(here, "op", l.opacity, "hidden", l.isHidden)
            for x in (l.filters as? [NSObject]) ?? [] {
                for k in (x.perform(NSSelectorFromString("inputKeys"))?.takeUnretainedValue() as? [String]) ?? [] { if let v = x.value(forKey: k) { print(here, x.value(forKey: "name") ?? "", k, v) } }
            }
            for k in ["scale", "effect", "zoom", "marginWidth"] where l.responds(to: NSSelectorFromString(k)) { print(here, k, l.value(forKey: k) ?? "nil") }
            l.sublayers?.forEach { walk($0, here) }
        }
        walk(g.layer!, "")
    }
    describe(keep[1].contentView!.subviews[8], "8 active")
    describe(keep[4].contentView!.subviews[8], "8 plain")
    describe(keep[1].contentView!.subviews[1], "1 active")
}
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
