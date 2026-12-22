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
func layers(_ l: CALayer) -> [CALayer] { [l] + (l.sublayers ?? []).flatMap(layers) }
func tune(_ g: NSView, white: Double, black: Double, sat: Double, blur: Double?) {
    guard let b = layers(g.layer!).first(where: { String(describing: type(of: $0)) == "CABackdropLayer" }) else { print("no backdrop"); return }
    let p = "filters.glassBackground."
    b.setValue(white, forKeyPath: p + "inputFaceColorMatrixWhite"); b.setValue(black, forKeyPath: p + "inputFaceColorMatrixBlack")
    b.setValue(sat, forKeyPath: p + "inputFaceColorMatrixSaturation"); b.setValue(CGColor(red: 1, green: 1, blue: 1, alpha: 0), forKeyPath: p + "inputFaceColorMatrixFillColor")
    if let blur { b.setValue(blur, forKeyPath: p + "inputBlurRadius") }
}
func describe(_ g: NSView, _ title: String) {
    let b = layers(g.layer!).first { String(describing: type(of: $0)) == "CABackdropLayer" }!
    let f = (b.filters as! [NSObject])[0]
    print("====", title, ["White", "Black", "Saturation", "FillColor"].map { "\($0)=\(String(describing: f.value(forKey: "inputFaceColorMatrix" + $0)).suffix(28))" }, "blur", f.value(forKey: "inputBlurRadius")!, "scale", b.value(forKey: "scale")!)
}
final class RawBlur: NSView {
    override func makeBackingLayer() -> CALayer { (NSClassFromString("CABackdropLayer") as! CALayer.Type).init() }
    init(_ radius: Double) {
        super.init(frame: .zero); wantsLayer = true
        layer!.setValue(true, forKey: "windowServerAware")
        let F = NSClassFromString("CAFilter") as! NSObject.Type
        let f = F.perform(NSSelectorFromString("filterWithName:"), with: "gaussianBlur")!.takeUnretainedValue() as! NSObject
        f.setValue(radius, forKey: "inputRadius"); f.setValue(true, forKey: "inputNormalizeEdges")
        layer!.filters = [f]
        let shade = CALayer(); shade.backgroundColor = CGColor(gray: 0, alpha: 0.1); shade.frame = CGRect(x: 0, y: 0, width: 400, height: 2000); layer!.addSublayer(shade)
    }
    required init?(coder: NSCoder) { nil }
}
typealias V = (adaptive: Int, tuned: Bool, blur: Double?, white: Double, black: Double, sat: Double)
let rows: [V] = [(1, false, nil, 0, 0, 0), (1, true, nil, 0.8, 0.118, 1.9), (2, true, nil, 0.8, 0.118, 1.9), (0, true, nil, 0.8, 0.118, 1.9), (2, true, 2, 0.8, 0.118, 1.9), (2, true, 3, 0.8, 0.118, 1.9), (2, true, 4, 0.8, 0.118, 1.9), (2, true, 6, 0.8, 0.118, 1.9), (2, false, nil, 0, 0, 0), (0, false, nil, 0, 0, 0), (1, true, nil, 0.8, 0.118, 1.5)]
let blurs: [Double?] = [nil, 2, 4, 6, 9]
if CommandLine.arguments.count == 1 {
var keep: [NSPanel] = []
for (i, blur) in blurs.enumerated() {
    let x = 1310 - 304 * CGFloat(i)
    let p = ActivePanel(contentRect: NSRect(x: x - 5, y: 0, width: 302, height: H - 37), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false
    let root = Flipped(frame: NSRect(x: 0, y: 0, width: 302, height: H - 37)); root.wantsLayer = true
    if let blur { let v = RawBlur(blur); v.frame = NSRect(x: 0, y: 0, width: 302, height: 900); root.addSubview(v) }
    for (j, _) in rows.enumerated() {
        let g = NSGlassEffectView(frame: NSRect(x: 5, y: 5 + 76 * CGFloat(j), width: 292, height: 64))
        g.cornerRadius = 26; call(g, "variant", 8); g.appearance = NSAppearance(named: .darkAqua)
        g.contentView = NSView(); call(g, "adaptiveAppearance", rows[j].adaptive)
        root.addSubview(g)
    }
    p.contentView = root; p.orderFrontRegardless(); keep.append(p)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
    for p in keep { for (g, r) in zip(p.contentView!.subviews.filter { $0 is NSGlassEffectView }, rows) where r.tuned { tune(g, white: r.white, black: r.black, sat: r.sat, blur: r.blur) } }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
    for (j, g) in keep[1].contentView!.subviews.filter({ $0 is NSGlassEffectView }).enumerated() { describe(g, "row \(j)") }
}
}
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
