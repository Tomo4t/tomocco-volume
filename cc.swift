import AppKit
setbuf(stdout, nil)
// Lists every on-screen window of Control Center: which one is the open panel, and how early can it be seen?
func windows() -> [[String: Any]] {
    ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { ($0[kCGWindowOwnerName as String] as? String ?? "").contains("Control Center") || ($0[kCGWindowOwnerName as String] as? String ?? "").contains("ControlCenter") }
}
func line(_ w: [String: Any]) -> String {
    let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
    return "#\(w[kCGWindowNumber as String]!) layer=\(w[kCGWindowLayer as String]!) alpha=\(w[kCGWindowAlpha as String]!) x=\(Int(b.minX)) y=\(Int(b.minY)) w=\(Int(b.width)) h=\(Int(b.height)) name=\(w[kCGWindowName as String] ?? "-") pid=\(w[kCGWindowOwnerPID as String]!)"
}
var last = Set<String>(); let t0 = Date(); let end = Double(CommandLine.arguments[1])!
print("screen", NSScreen.main!.frame, NSScreen.main!.visibleFrame, "bundle", NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").map(\.processIdentifier))
while Date().timeIntervalSince(t0) < end {
    let now = Set(windows().map(line))
    if now != last { let t = String(format: "%.2f", Date().timeIntervalSince(t0)); for x in now.subtracting(last).sorted() { print("\(t) + \(x)") }; for x in last.subtracting(now).sorted() { print("\(t) - \(x)") }; last = now }
    usleep(20_000)
}
