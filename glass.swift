import AppKit
import Metal
setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.main!

// Something with fine detail and strong colours to look through.
final class Backdrop: NSView {
    override func draw(_ r: NSRect) {
        NSGradient(colors: [NSColor(red: 0.03, green: 0.1, blue: 0.16, alpha: 1), NSColor(red: 0.08, green: 0.2, blue: 0.22, alpha: 1)])!.draw(in: bounds, angle: -60)
        var g = SystemRandomNumberGenerator(); _ = g.next()
        srand48(4)
        for _ in 0..<2600 {
            let s = 8 + drand48() * 46
            NSColor(red: 0.45 + drand48() * 0.3, green: 0.5 + drand48() * 0.25, blue: 0.15 + drand48() * 0.2, alpha: 0.8).setFill()
            let x = drand48() * bounds.width, y = drand48() * bounds.height
            if sin(x / 90) + cos(y / 70) > 0.1 { NSBezierPath(ovalIn: NSRect(x: x, y: y, width: s, height: s * 0.7)).fill() }
        }
        NSColor(white: 0.1, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 700, y: 500, width: 720, height: 300), xRadius: 12, yRadius: 12).fill()
        ("What do you want to play?" as NSString).draw(at: NSPoint(x: 1010, y: 740), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white])
    }
}
let back = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
back.contentView = Backdrop(); back.ignoresMouseEvents = true; back.orderFrontRegardless()

func call(_ o: NSObject, _ name: String, _ v: Int) {
    let s = NSSelectorFromString(name)
    guard o.responds(to: s) else { print("no \(name)"); return }
    typealias F = @convention(c) (AnyObject, Selector, Int) -> Void
    unsafeBitCast(o.method(for: s), to: F.self)(o, s, v)
}
func dump(_ l: CALayer, _ depth: Int = 0) {
    let p = String(repeating: "  ", count: depth)
    let f = (l.filters ?? []).map { ($0 as AnyObject).description ?? "" }
    print("\(p)\(type(of: l)) \(l.frame) hidden=\(l.isHidden) op=\(l.opacity) bg=\(l.backgroundColor.map { "\($0.components ?? [])" } ?? "-") filters=\(f) comp=\(String(describing: l.compositingFilter)) mask=\(l.mask != nil) r=\(l.cornerRadius)")
    if depth < 9 { l.sublayers?.forEach { dump($0, depth + 1) } }
}

// Methods of the glass view, for reference.
var n: UInt32 = 0
if let list = class_copyMethodList(NSClassFromString("NSGlassEffectView"), &n) {
    print("methods:", (0..<Int(n)).map { NSStringFromSelector(method_getName(list[$0])) }.filter { $0.hasPrefix("set") || $0.hasPrefix("_") }.joined(separator: " "))
}

final class Flipped: NSView { override var isFlipped: Bool { true } }
func tile(_ variant: Int, _ dark: Bool?, _ y: CGFloat, _ text: String) -> NSView {
    let g = NSGlassEffectView(frame: NSRect(x: 18, y: y, width: 292, height: 64))
    g.cornerRadius = 26
    call(g, "set_variant:", variant)
    if let dark { g.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
    let c = NSView(frame: NSRect(x: 0, y: 0, width: 292, height: 64))
    let l = NSTextField(labelWithString: text); l.font = .systemFont(ofSize: 13, weight: .semibold); l.textColor = .labelColor
    l.frame = NSRect(x: 16, y: 34, width: 260, height: 18); c.addSubview(l)
    let bar = NSView(frame: NSRect(x: 47, y: 18, width: 150, height: 4)); bar.wantsLayer = true; bar.layer!.backgroundColor = .white; bar.layer!.cornerRadius = 2; c.addSubview(bar)
    g.contentView = c
    return g
}
func column(_ index: CGFloat, _ blur: NSView?, _ tiles: [NSView]) -> NSPanel {
    let w: CGFloat = 328, h: CGFloat = 620
    let p = NSPanel(contentRect: NSRect(x: screen.frame.maxX - 14 - 292 - 304 * index - 18, y: screen.frame.maxY - 42 - h + 18, width: w, height: h), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false
    let root = Flipped(frame: NSRect(x: 0, y: 0, width: w, height: h)); root.wantsLayer = true
    if let blur { blur.frame = root.bounds; root.addSubview(blur) }
    tiles.forEach { root.addSubview($0) }
    p.contentView = root; p.orderFrontRegardless()
    return p
}
func feather(_ size: NSSize) -> NSImage {
    NSImage(size: size, flipped: false) { r in
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.setShadow(offset: .zero, blur: 40, color: .black)
        ctx.setFillColor(.black)
        ctx.fill(r.insetBy(dx: 40, dy: 40))
        return true
    }
}
final class RawBlur: NSView {
    override func makeBackingLayer() -> CALayer {
        let c = NSClassFromString("CABackdropLayer") as! CALayer.Type
        return c.init()
    }
    init() {
        super.init(frame: .zero); wantsLayer = true
        layer!.setValue(true, forKey: "windowServerAware")
        layer!.setValue("lab", forKey: "groupName")
        layer!.setValue(0.25, forKey: "scale")
        let F = NSClassFromString("CAFilter") as! NSObject.Type
        let f = F.perform(NSSelectorFromString("filterWithName:"), with: "gaussianBlur")!.takeUnretainedValue() as! NSObject
        f.setValue(20, forKey: "inputRadius"); f.setValue(true, forKey: "inputNormalizeEdges")
        layer!.filters = [f]
    }
    required init?(coder: NSCoder) { nil }
}
let vev = NSVisualEffectView(); vev.material = .fullScreenUI; vev.blendingMode = .behindWindow; vev.state = .active; vev.maskImage = feather(NSSize(width: 328, height: 620))
let set1: () -> [NSView] = { [tile(8, true, 18, "8 dark"), tile(8, false, 94, "8 light"), tile(1, true, 170, "1 dark"), tile(1, false, 246, "1 light"), tile(19, true, 322, "19 dark"), tile(0, true, 398, "0 dark"), tile(9, true, 474, "9 dark")] }
var panels: [NSPanel] = []
panels.append(column(1, nil, set1()))
panels.append(column(2, vev, set1()))
panels.append(column(3, RawBlur(), set1()))
DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    print("== glass 8"); dump(panels[0].contentView!.subviews[0].layer!)
    print("== visual effect"); dump(vev.layer!)
    print("reduce transparency", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency, "motion", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    print("metal", MTLCreateSystemDefaultDevice()?.name ?? "none")
}
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
