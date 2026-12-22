// FineTune/Views/Panel/AppIconLoader.swift
import AppKit

/// Fetches app icons away from the main thread and keeps them.
///
/// macOS's icon service can take very long to answer and blocks whoever asked. So it gets a queue
/// of its own, and the icon file inside the app serves as a stand-in until it answers.
@MainActor
enum AppIconLoader {
    private struct Picture: @unchecked Sendable { let image: CGImage }

    private static var cache: [String: NSImage] = [:]
    private nonisolated static let serviceQueue = DispatchQueue(label: "icons.service", qos: .userInitiated)
    private nonisolated static let fileQueue = DispatchQueue(label: "icons.file", qos: .userInitiated)

    static func cached(_ key: String) -> NSImage? { cache[key] }

    /// The icon as macOS shows it everywhere else.
    static func systemIcon(_ key: String, pid: pid_t?, bundleID: String?) async -> NSImage? {
        if let image = cache[key] { return image }
        let image = await run(on: serviceQueue) {
            appURL(pid: pid, bundleID: bundleID).flatMap { draw(NSWorkspace.shared.icon(forFile: $0.path)) }
        }
        if let image { cache[key] = image }
        return image
    }

    /// The icon file the app itself carries. Does not involve the icon service.
    static func fileIcon(pid: pid_t?, bundleID: String?) async -> NSImage? {
        await run(on: fileQueue) {
            guard let url = appURL(pid: pid, bundleID: bundleID),
                  let bundle = Bundle(url: url),
                  let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
                  let file = bundle.url(forResource: name, withExtension: name.hasSuffix(".icns") ? nil : "icns"),
                  let icon = NSImage(contentsOf: file) else { return nil }
            return draw(icon)
        }
    }

    private static func run(on queue: DispatchQueue, _ work: @escaping @Sendable () -> CGImage?) async -> NSImage? {
        let picture = await withCheckedContinuation { (done: CheckedContinuation<Picture?, Never>) in
            queue.async { done.resume(returning: work().map(Picture.init)) }
        }
        return picture.map { NSImage(cgImage: $0.image, size: NSSize(width: 34, height: 34)) }
    }

    private nonisolated static func appURL(pid: pid_t?, bundleID: String?) -> URL? {
        pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
            ?? bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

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
}
