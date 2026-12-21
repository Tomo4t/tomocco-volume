@MainActor
protocol AudioProcessMonitoring: AnyObject {
    var activeApps: [AudioApp] { get }
    var onAppsChanged: (([AudioApp]) -> Void)? { get set }

    /// True while the screen is being shared or recorded together with the Mac's sound.
    var isScreenSoundCaptured: Bool { get }
    var onScreenSoundCaptureChanged: (() -> Void)? { get set }

    func start()
    func stop()
}

extension AudioProcessMonitoring {
    var isScreenSoundCaptured: Bool { false }
    var onScreenSoundCaptureChanged: (() -> Void)? {
        get { nil }
        set {}
    }
}
