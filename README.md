# Tomocco Volume

A volume slider for every app on your Mac, in Apple's Liquid Glass. It lives in the menu bar and drops down like Control Center.

It is a fork of [FineTune](https://github.com/ronitsingh10/FineTune) by Ronit Singh. The audio engine is his; the interface and the behaviour described below are new.

## Install

Needs macOS 15.4 or later. The glass look needs macOS 26; older versions get a frosted panel.

```sh
curl -L -o /tmp/tomocco-volume.zip https://github.com/Tomo4t/tomocco-volume/releases/latest/download/Tomocco-Volume.zip \
  && ditto -x -k /tmp/tomocco-volume.zip /Applications && open "/Applications/Tomocco Volume.app"
```

Allow **Screen & System Audio Recording** when macOS asks. If FineTune is installed, quit it first: two mixers would fight over the same apps.

The app is not notarized by Apple. Downloaded with a browser instead of the command above, macOS blocks it until you choose **Open Anyway** in System Settings → Privacy & Security.

## Using it

- Click the menu bar icon to open the panel, drag a slider, click an app's icon to mute it. Scrolling over a slider works too.
- Right-click an app for boost, output device, equalizer, keeping it in the list, reset, or leaving it alone.
- Right-click the menu bar icon for settings and to quit.

## Screen sharing

A call app such as Discord records each app's own sound when you share your screen. macOS only silences that sound on its way to your speakers, so an app that is rerouted to change its volume reaches your friends twice: once as it is, and once as the copy.

- **An app at 100% is not rerouted at all**, so friends hear it once.
- **Turned-down apps** are still doubled during a share. The panel shows a switch while you share: *Full volume while sharing* hands them back to macOS until the share ends.
- **Muted apps** are muted only for you. Friends still hear them, once.
- Call apps never get app-wide processing, so people on the call do not hear themselves.

Some versions of macOS 26 stop feeding an app's sound to the mixer when a share starts, which would leave that app silent. The app notices and reconnects by itself.

## Building

Open `FineTune.xcodeproj` in Xcode 26 or later, or push to `main` and let GitHub build it (`.github/workflows/build.yml`). A push to `main` with a new `MARKETING_VERSION` publishes a release.

The new code is in `FineTune/Views/Panel`, `FineTune/Models/CallApps.swift` and the *Only Rerouting What Was Changed* and *Dead Taps* sections of `AudioEngine.swift`.

## License

[GPL v3](LICENSE), like FineTune. If you share a changed version, its source has to be open as well.
