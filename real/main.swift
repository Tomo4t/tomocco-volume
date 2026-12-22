import AppKit
import SwiftUI
setbuf(stdout, nil)
struct VisualEffectBackground: View { let material: NSVisualEffectView.Material; var body: some View { Color.gray } }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screen = NSScreen.main!
let isPhoto = CommandLine.arguments.contains("photo")

final class Backdrop: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
        NSColor(red: 0.05, green: 0.14, blue: 0.19, alpha: 1).setFill(); bounds.fill()
        srand48(isPhoto ? 5 : 11)
        if isPhoto {
            for _ in 0..<2600 {
                let s = 8 + drand48() * 46
                NSColor(red: 0.45 + drand48() * 0.3, green: 0.5 + drand48() * 0.25, blue: 0.15 + drand48() * 0.2, alpha: 0.8).setFill()
                let x = drand48() * bounds.width, y = drand48() * bounds.height
                if sin(x / 90) + cos(y / 70) > 0.1 { NSBezierPath(ovalIn: NSRect(x: x, y: y, width: s, height: s * 0.7)).fill() }
            }
            NSColor(white: 0.1, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: 700, y: 180, width: 760, height: 600), xRadius: 12, yRadius: 12).fill()
            for i in 0..<12 { ("What do you want to play? Liked music" as NSString).draw(at: NSPoint(x: 1010, y: 200 + 48 * i), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white]) }
            return
        }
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

let margin = NSEdgeInsets(top: 12, left: 90, bottom: 90, right: 12)
struct Tile: View {
    let title: String, value: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 4.5) {
            HStack { Text(title).font(.system(size: 13, weight: .semibold)); Spacer(); Text("\(Int(value * 100))%").font(.system(size: 12)).foregroundStyle(.secondary) }
            HStack(spacing: 9) { Image(systemName: "speaker.wave.3.fill").font(.system(size: 13)).frame(width: 22, height: 22)
                Capsule().fill(.white.opacity(0.22)).frame(height: 4).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 229 * value, height: 4) } }
        }
        .padding(.horizontal, 16).padding(.top, 7.5).padding(.bottom, 9).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).glassTile()
    }
}
struct Column: View {
    var body: some View {
        VStack(spacing: 12) { ForEach(["Discord", "Slay the Spire 2", "Unity", "Music", "Safari", "Podcasts"], id: \.self) { Tile(title: $0, value: $0 == "Music" ? 0.45 : 1) } }
            .frame(width: 292)
            .padding(EdgeInsets(top: margin.top, leading: margin.left, bottom: margin.bottom, trailing: margin.right))
            .background { ControlCenterBackdrop(fade: margin) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .controlCenterColors()
    }
}
let panel = GlassPanel()
panel.appearance = NSAppearance(named: .darkAqua)
let host = NSHostingView(rootView: Column()); host.sizingOptions = []
panel.contentView = host
let h: CGFloat = 12 + 700 + 90
panel.setFrame(NSRect(x: 1310 - 90, y: screen.frame.maxY - 30 - h, width: 90 + 292 + 12, height: h), display: true)
func show() { panel.orderFrontRegardless(); panel.animate(open: true, scale: 0.92, anchor: CGPoint(x: 1, y: 0), duration: 0.36) }
func hide() { panel.animate(open: false, scale: 0.92, anchor: CGPoint(x: 1, y: 0), duration: 0.2) }
func look(_ when: String) {
    func all(_ l: CALayer) -> [CALayer] { [l] + (l.sublayers ?? []).flatMap(all) }
    for l in all(host.layer!) { for f in (l.filters as? [NSObject]) ?? [] where f.value(forKey: "name") as? String == "glassBackground" {
        print(when, ["White", "Black", "Saturation"].map { f.value(forKey: "inputFaceColorMatrix" + $0)! }, f.value(forKey: "inputBlurRadius")!, "key", panel.isKeyWindow); return } }
    print(when, "no glass layer")
}
func after(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
if CommandLine.arguments.contains("loop") {
    for i in 0..<20 { after(3 + Double(i) * 2, show); after(4 + Double(i) * 2, hide) }
} else {
    after(1) { show(); after(0.05) { look("first") }; after(1) { look("1s") } }
    after(14) { look("before key"); panel.makeKey(); after(1) { look("after key") } }
}
after(70) { exit(0) }
app.run()
