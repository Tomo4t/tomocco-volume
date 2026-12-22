// FineTune/Views/Panel/AppIconLoader.swift
import AppKit

/// Fetches app icons away from the main thread and keeps them.
@MainActor
enum AppIconLoader {
    private struct Picture: @unchecked Sendable { let image: CGImage }

    private static var cache: [String: NSImage] = [:]

    static func cached(_ key: String) -> NSImage? { cache[key] }

    static func load(_ key: String, pid: pid_t?, bundleID: String?) async -> NSImage? {
        if let image = cache[key] { return image }
        let picture = await Task.detached(priority: .userInitiated) { () -> Picture? in
            let running = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
            let installed = { bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }
            guard let url = running ?? installed() else { return nil }
            // Drawn here as well, because an icon is only really loaded once it is drawn.
            var size = CGRect(x: 0, y: 0, width: 128, height: 128)
            return NSWorkspace.shared.icon(forFile: url.path)
                .cgImage(forProposedRect: &size, context: nil, hints: nil)
                .map(Picture.init)
        }.value
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture.image, size: NSSize(width: 34, height: 34))
        cache[key] = image
        return image
    }
}
