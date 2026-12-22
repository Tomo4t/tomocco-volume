// FineTune/Views/Panel/ControlCenterWatcher.swift
import AppKit

/// Notices when the person opens and closes Control Center.
///
/// Apple offers no notification for it and lets other apps put only buttons and switches inside,
/// no sliders. So the panel opens beside it instead. Everything used here is public and needs no
/// permission: mouse clicks (not keys) in other apps, and the owner, frame and opacity of windows.
@MainActor
final class ControlCenterWatcher {
    /// Called with the screen and the height of its menu bar.
    var onOpen: ((NSScreen, CGFloat) -> Void)?
    var onClose: (() -> Void)?

    /// Where Control Center's own tiles are, measured on macOS 26.
    static let columnWidth: CGFloat = 292
    static let columnInset: CGFloat = 14
    static let columnGap: CGFloat = 12
    static let topInset: CGFloat = 12
    /// Extra room at the top while the microphone or the screen is in use and macOS names the app.
    static let privacyLabelHeight: CGFloat = 28

    private static let statusItemLayer = 25

    /// Off in demo mode, so the build server tests the harder case of not having the permission.
    private static var canSeeNames: Bool {
        #if DEBUG
        DemoMode.scene == nil
        #else
        true
        #endif
    }

    private struct Window {
        let frame: CGRect
        let layer: Int
        let alpha: Double
        let name: String?
    }

    private var monitor: Any?
    private var watch: Task<Void, Never>?
    private(set) var isOpen = false

    static var isSupported: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    func start() {
        guard monitor == nil, Self.isSupported else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.mouseDown(at: NSEvent.mouseLocation)
        }
    }

    private func mouseDown(at point: NSPoint) {
        guard watch == nil,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }),
              point.y > screen.frame.maxY - 44,
              let menuBarHeight = menuBarHeight(ifControlCenterIconAt: point, on: screen) else { return }

        watch = Task { @MainActor [weak self] in
            defer { self?.watch = nil }
            // It appears within a few frames of the click. If it does not, the click closed it.
            var panel: Window?
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(16))
                panel = self?.openPanel()
                if panel != nil { break }
            }
            guard let first = panel, let self else { return }
            self.isOpen = true
            self.onOpen?(screen, menuBarHeight)

            var brightest = first.alpha
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                // Gone, fading out, or grown into its editing view.
                guard let now = self.openPanel(), now.alpha > brightest - 0.03,
                      now.frame.height < first.frame.height + 250, now.frame.width < first.frame.width + 250 else { break }
                brightest = max(brightest, now.alpha)
            }
            self.isOpen = false
            self.onClose?()
        }
    }

    /// Control Center's icon is always the one left of the clock, which is always last.
    private func menuBarHeight(ifControlCenterIconAt point: NSPoint, on screen: NSScreen) -> CGFloat? {
        // Window lists count from the top of the main screen, AppKit from its bottom.
        let mainTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let flipped = CGPoint(x: point.x, y: mainTop - point.y)
        let menuBar = CGRect(x: screen.frame.minX - 1, y: mainTop - screen.frame.maxY - 10, width: screen.frame.width + 2, height: 60)
        let items = windows()
            .filter { $0.layer == Self.statusItemLayer && menuBar.contains($0.frame) }
            .sorted { $0.frame.minX < $1.frame.minX }
        // Names are only visible with screen recording permission, so the position has to do as well.
        guard let icon = items.first(where: { $0.name?.hasPrefix("BentoBox") == true }) ?? items.dropLast().last,
              icon.frame.insetBy(dx: -2, dy: -8).contains(flipped) else { return nil }
        return icon.frame.maxY - (mainTop - screen.frame.maxY)
    }

    private func openPanel() -> Window? {
        windows().first { $0.layer != Self.statusItemLayer && $0.alpha > 0.05 && (500...950).contains($0.frame.width) && $0.frame.height > 400 }
    }

    /// On-screen windows of the Control Center process, which also hosts the menu bar's icons.
    private func windows() -> [Window] {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").map(\.processIdentifier))
        guard !pids.isEmpty,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Window(
                frame: frame,
                layer: info[kCGWindowLayer as String] as? Int ?? 0,
                alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                name: Self.canSeeNames ? info[kCGWindowName as String] as? String : nil
            )
        }
    }
}
