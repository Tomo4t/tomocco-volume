// FineTune/Views/Panel/AppIconLoader.swift
import AppKit

/// Fetches app icons away from the main thread and keeps them.
@MainActor
enum AppIconLoader {
    private struct Picture: @unchecked Sendable { let image: CGImage }

    private static var cache: [String: NSImage] = [:]

    static func cached(_ key: String) -> NSImage? { cache[key] }

    /// Drawn right away, because an icon is only really loaded once it is drawn.
    private nonisolated static func draw(_ icon: NSImage) -> CGImage? {
        let side = 128
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    static func load(_ key: String, pid: pid_t?, bundleID: String?) async -> NSImage? {
        if let image = cache[key] { return image }
        #if DEBUG
        let asked = ProcessInfo.processInfo.systemUptime
        #endif
        let picture = await Task.detached(priority: .userInitiated) { () -> Picture? in
            let running = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
            let installed = { bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }
            guard let url = running ?? installed() else { return nil }
            return draw(NSWorkspace.shared.icon(forFile: url.path)).map(Picture.init)
        }.value
        #if DEBUG
        if DemoMode.scene != nil {
            print("icon \(key): \(picture == nil ? "none" : "loaded") after \(ProcessInfo.processInfo.systemUptime - asked) s")
            fflush(stdout)
        }
        #endif
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture.image, size: NSSize(width: 34, height: 34))
        cache[key] = image
        return image
    }
}
