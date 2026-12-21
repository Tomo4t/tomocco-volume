// FineTune/Models/CallApps.swift
import Foundation

/// Voice and video call apps.
///
/// Rerouting one of these through a process tap makes its sound come out of *this* app instead.
/// A call app leaves its own sound out of the screen share it sends, but it cannot know that our
/// sound is really its own, so the people on the call hear themselves back. Tapping can also break
/// the app's echo cancellation. `AudioEngine` therefore keeps app-wide features such as loudness
/// away from call apps, and the panel warns when one of them was turned down.
nonisolated enum CallApps {
    /// Matched as prefixes, so Discord PTB/Canary and both Teams generations are covered.
    private static let bundleIDPrefixes: [String] = [
        "com.hnc.Discord",
        "dev.vencord.vesktop",
        "org.equicord.equibop",
        "app.legcord",
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.apple.FaceTime",
        "net.whatsapp.WhatsApp",
        "com.tinyspeck.slackmacgap",
        "ru.keepcoder.Telegram",
        "com.tdesktop.Telegram",
        "org.whispersystems.signal-desktop",
        "com.skype.skype",
        "com.cisco.webex",
        "Cisco-Systems.Spark",
        "com.teamspeak.TeamSpeak",
        "net.sourceforge.mumble",
    ]

    static func contains(_ bundleID: String?) -> Bool {
        guard let bundleID = bundleID?.lowercased() else { return false }
        return bundleIDPrefixes.contains { bundleID.hasPrefix($0.lowercased()) }
    }
}
