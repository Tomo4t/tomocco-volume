import AppKit
import AVFoundation
import CoreAudio
import AudioToolbox
import ScreenCaptureKit

setbuf(stdout, nil)
func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
let sys = AudioObjectID(kAudioObjectSystemObject)
func u32(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 { var a = addr(s), v: UInt32 = 0, z = UInt32(4); return AudioObjectGetPropertyData(o, &a, 0, nil, &z, &v) == noErr ? v : 9 }
func str(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String { var a = addr(s), z = UInt32(MemoryLayout<CFString?>.size); var v: Unmanaged<CFString>?; return AudioObjectGetPropertyData(o, &a, 0, nil, &z, &v) == noErr ? (v?.takeRetainedValue() as String? ?? "") : "?" }
func processes() -> [AudioObjectID] { var a = addr(kAudioHardwarePropertyProcessObjectList), z: UInt32 = 0; AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &z); var l = [AudioObjectID](repeating: 0, count: Int(z) / 4); AudioObjectGetPropertyData(sys, &a, 0, nil, &z, &l); return l }
func object(pid: pid_t) -> AudioObjectID { var a = addr(kAudioHardwarePropertyTranslatePIDToProcessObject), p = pid, v = AudioObjectID(0), z = UInt32(4); AudioObjectGetPropertyData(sys, &a, 4, &p, &z, &v); return v }
func watcher() -> String {
    guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW), let f = dlsym(h, "SLSIsScreenWatcherPresent") ?? dlsym(h, "CGSIsScreenWatcherPresent") else { return "no symbol" }
    return "\(unsafeBitCast(f, to: (@convention(c) () -> Bool).self)())"
}
func signals(_ tag: String) {
    print("SIGNALS [\(tag)] screenWatcher=\(watcher())")
    for o in processes() {
        let run = u32(o, kAudioProcessPropertyIsRunning), i = u32(o, kAudioProcessPropertyIsRunningInput), out = u32(o, kAudioProcessPropertyIsRunningOutput)
        if run == 1 || i == 1 || out == 1 { print("   running: \(str(o, kAudioProcessPropertyBundleID)) in=\(i) out=\(out)") }
    }
    let ps = Process(); ps.executableURL = URL(fileURLWithPath: "/bin/sh"); ps.arguments = ["-c", "ps axo comm | grep -iE 'replayd|screencapture|SCRecording' | sort | uniq -c | sed 's/^/   ps: /'"]; try? ps.run(); ps.waitUntilExit()
}
func level(_ x: [Float], _ f: Double, _ sr: Double) -> String {
    guard x.count > 4800 else { return "no samples" }
    let w = 2 * Double.pi * f / sr; var s1 = 0.0, s2 = 0.0
    for v in x { let s = Double(v) + 2 * cos(w) * s1 - s2; s2 = s1; s1 = s }
    let p = s1 * s1 + s2 * s2 - 2 * cos(w) * s1 * s2
    let amp = 2 * sqrt(max(p, 0)) / Double(x.count)
    return amp < 1e-6 ? "silent" : String(format: "%.1f dB", 20 * log10(amp))
}

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    var left: [Float] = []; let q = DispatchQueue(label: "a")
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .audio else { return }
        try? b.withAudioBufferList { l, _ in guard let m = l.first?.mData else { return }; left += UnsafeBufferPointer(start: m.assumingMemoryBound(to: Float.self), count: Int(l.first!.mDataByteSize) / 4) }
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { print("stream stopped: \(e)") }
}

let args = CommandLine.arguments
switch args[1] {
case "tone": // tone <hz>: an ordinary app playing a sine
    let hz = Double(args[2])!, e = AVAudioEngine(); var ph = 0.0
    let n = AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!) { _, _, c, l in
        for f in 0..<Int(c) { let v = Float(sin(ph) * 0.2); ph += 2 * .pi * hz / 48000; for b in UnsafeMutableAudioBufferListPointer(l) { b.mData!.assumingMemoryBound(to: Float.self)[f] = v } }
        return noErr
    }
    e.attach(n); e.connect(n, to: e.mainMixerNode, format: nil); try e.start(); RunLoop.main.run()

case "mixer": // mixer <pid>: taps+mutes that app like FineTune and plays 2 kHz so its own output is recognisable
    let target = object(pid: pid_t(args[2])!)
    let d = CATapDescription(stereoMixdownOfProcesses: [target]); d.uuid = UUID(); d.muteBehavior = .mutedWhenTapped; d.isPrivate = true
    var tap = AudioObjectID(0); print("create tap:", AudioHardwareCreateProcessTap(d, &tap), "target", target)
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice), dev = AudioObjectID(0), z = UInt32(4); AudioObjectGetPropertyData(sys, &a, 0, nil, &z, &dev)
    let uid = str(dev, kAudioDevicePropertyDeviceUID); print("output:", str(dev, kAudioObjectPropertyName), uid)
    let desc: [String: Any] = [kAudioAggregateDeviceNameKey: "Lab", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: uid, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
        kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]], kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]]]
    var agg = AudioObjectID(0); print("aggregate:", AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)); usleep(300_000)
    var ph = 0.0, peak: Float = 0, id: AudioDeviceIOProcID?
    print("ioproc:", AudioDeviceCreateIOProcIDWithBlock(&id, agg, nil) { _, i, _, o, _ in
        for b in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: i)) { if let m = b.mData?.assumingMemoryBound(to: Float.self) { for k in 0..<Int(b.mDataByteSize) / 4 { peak = max(peak, abs(m[k])) } } }
        for b in UnsafeMutableAudioBufferListPointer(o) { let ch = Int(b.mNumberChannels), m = b.mData!.assumingMemoryBound(to: Float.self); for f in 0..<Int(b.mDataByteSize) / 4 / max(ch, 1) { let v = Float(sin(ph) * 0.2); ph += 2 * .pi * 2000 / 48000; for c in 0..<ch { m[f * ch + c] = v } } }
    }, "start:", AudioDeviceStart(agg, id))
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { print("tapped input peak:", peak) }
    if args.contains("app") { let app = NSApplication.shared; app.setActivationPolicy(.accessory); app.run() } else { RunLoop.main.run() }

case "record": // record <label> [excluding bundle ids…]: whole-screen share with sound, as a call app does it
    Task {
        do {
            let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let out = c.applications.filter { args.dropFirst(3).contains($0.bundleIdentifier) }
            print("== \(args[2]) | excluded:", out.map(\.bundleIdentifier), "| lab known as app:", c.applications.filter { $0.bundleIdentifier.contains("lab") }.map(\.bundleIdentifier))
            let cfg = SCStreamConfiguration(); cfg.capturesAudio = true; cfg.sampleRate = 48000; cfg.channelCount = 2; cfg.width = 320; cfg.height = 200
            let r = Recorder(), s = SCStream(filter: SCContentFilter(display: c.displays[0], excludingApplications: out, exceptingWindows: []), configuration: cfg, delegate: r)
            try s.addStreamOutput(r, type: .screen, sampleHandlerQueue: r.q); try s.addStreamOutput(r, type: .audio, sampleHandlerQueue: r.q)
            try await s.startCapture(); try await Task.sleep(for: .seconds(1)); r.q.sync { r.left = [] }
            try await Task.sleep(for: .seconds(3))
            let sp = Process(); sp.executableURL = URL(fileURLWithPath: args[0]); sp.arguments = ["speaker", "during share, \(args[2])"]; try sp.run(); sp.waitUntilExit()
            let x = r.q.sync { r.left }
            print("FRIENDS \(args[2]): tone=\(level(x, 1000, 48000)) samples=\(x.count)")
            try await s.stopCapture()
        } catch { print("record failed: \(error)") }
        exit(0)
    }
    RunLoop.main.run()

case "globaltap": // the other way a call app can grab system sound
    let ex = args.dropFirst(3).compactMap { pid_t($0) }.map(object)
    let d = CATapDescription(stereoGlobalTapButExcludeProcesses: Array(ex)); d.uuid = UUID(); d.isPrivate = true
    var tap = AudioObjectID(0); print("== \(args[2]) global tap:", AudioHardwareCreateProcessTap(d, &tap))
    let desc: [String: Any] = [kAudioAggregateDeviceNameKey: "LabG", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString]]]
    var agg = AudioObjectID(0); print("aggregate:", AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)); usleep(300_000)
    var x: [Float] = [], id: AudioDeviceIOProcID?; let q = DispatchQueue(label: "g")
    AudioDeviceCreateIOProcIDWithBlock(&id, agg, q) { _, i, _, _, _ in let b = i.pointee.mBuffers; if let m = b.mData?.assumingMemoryBound(to: Float.self) { let ch = max(1, Int(b.mNumberChannels)); for k in stride(from: 0, to: Int(b.mDataByteSize) / 4, by: ch) { x.append(m[k]) } } }
    AudioDeviceStart(agg, id); sleep(3); signals("global tap running"); let y = q.sync { x }
    print("RESULT \(args[2]): samples=\(y.count) original(1k)=\(level(y, 1000, 48000)) ourCopy(2k)=\(level(y, 2000, 48000))"); exit(0)

case "speaker": // speaker <label>: what actually reaches the output device
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice), dev = AudioObjectID(0), z = UInt32(4); AudioObjectGetPropertyData(sys, &a, 0, nil, &z, &dev)
    var x: [Float] = [], id: AudioDeviceIOProcID?; let q = DispatchQueue(label: "s")
    AudioDeviceCreateIOProcIDWithBlock(&id, dev, q) { _, i, _, _, _ in let b = i.pointee.mBuffers; if let m = b.mData?.assumingMemoryBound(to: Float.self) { let ch = max(1, Int(b.mNumberChannels)); for k in stride(from: 0, to: Int(b.mDataByteSize) / 4, by: ch) { x.append(m[k]) } } }
    AudioDeviceStart(dev, id); sleep(2); let y = q.sync { x }
    let ours = processes().filter { str($0, kAudioProcessPropertyBundleID) == "com.tomocco.volume" }.map { "running=\(u32($0, kAudioProcessPropertyIsRunning)) out=\(u32($0, kAudioProcessPropertyIsRunningOutput))" }
    print("SPEAKER \(args[2]): tone=\(level(y, 1000, 48000)) samples=\(y.count) | Tomocco Volume \(ours)"); exit(0)

case "passthru": // passthru <pid> <mix|stream|unmuted> [restart|recreate every 12 s]: like FineTune, plays the tapped sound at half volume
    let target = object(pid: pid_t(args[2])!)
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice), dev = AudioObjectID(0), z = UInt32(4); AudioObjectGetPropertyData(sys, &a, 0, nil, &z, &dev)
    let uid = str(dev, kAudioDevicePropertyDeviceUID)
    var tap = AudioObjectID(0), agg = AudioObjectID(0), id: AudioDeviceIOProcID?, peak: Float = 0
    func build() {
        let d = args[3] == "stream" ? CATapDescription(processes: [target], deviceUID: uid, stream: 0) : CATapDescription(stereoMixdownOfProcesses: [target])
        d.uuid = UUID(); d.muteBehavior = args[3] == "unmuted" ? .unmuted : .mutedWhenTapped; d.isPrivate = true
        let e1 = AudioHardwareCreateProcessTap(d, &tap)
        let desc: [String: Any] = [kAudioAggregateDeviceNameKey: "Lab", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: uid, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]], kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]]]
        let e2 = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg); usleep(300_000)
        let e3 = AudioDeviceCreateIOProcIDWithBlock(&id, agg, nil) { _, i, _, o, _ in
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: i)), outs = UnsafeMutableAudioBufferListPointer(o)
            for b in outs { memset(b.mData!, 0, Int(b.mDataByteSize)) }
            // the tap comes after the device's own inputs (BlackHole has some)
            guard let src = ins.last, let sm = src.mData?.assumingMemoryBound(to: Float.self), let dst = outs.first, let dm = dst.mData?.assumingMemoryBound(to: Float.self) else { return }
            for k in 0..<min(Int(src.mDataByteSize), Int(dst.mDataByteSize)) / 4 { dm[k] = sm[k] * 0.5; peak = max(peak, abs(sm[k])) }
        }
        print("passthru \(args[3]) built:", e1, e2, e3, AudioDeviceStart(agg, id))
    }
    build()
    var n = 0
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
        n += 1; print("      tap input peak: \(peak)"); peak = 0
        guard args.count > 4, n % 6 == 0 else { return }
        if args[4] == "restart" { AudioDeviceStop(agg, id); print("      restart io:", AudioDeviceStart(agg, id)) }
        if args[4] == "recreate" { AudioDeviceStop(agg, id); AudioDeviceDestroyIOProcID(agg, id!); AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap); print("      recreating"); build() }
    }
    RunLoop.main.run()

case "share": // share <seconds>: keep a screen share with sound running
    Task {
        do {
            let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            let cfg = SCStreamConfiguration(); cfg.capturesAudio = true; cfg.sampleRate = 48000; cfg.channelCount = 2; cfg.width = 640; cfg.height = 400
            let r = Recorder(), s = SCStream(filter: SCContentFilter(display: c.displays[0], excludingApplications: [], exceptingWindows: []), configuration: cfg, delegate: r)
            try s.addStreamOutput(r, type: .screen, sampleHandlerQueue: r.q); try s.addStreamOutput(r, type: .audio, sampleHandlerQueue: r.q)
            try await s.startCapture(); print("share started")
            for i in 0..<(Int(args[2])! / 2) { r.q.sync { r.left = [] }; try await Task.sleep(for: .seconds(2)); let x = r.q.sync { r.left }; print("   friends \(i * 2)s: \(level(x, 1000, 48000)) (\(x.count))") }
            try await s.stopCapture(); print("share ended")
        } catch { print("share failed: \(error)") }
        exit(0)
    }
    RunLoop.main.run()

default: signals(args[1])
}
