import Foundation
import IOKit.ps
import CoreAudio

/// Everyday state that changes Clawd's mood outside Claude Code: battery,
/// how hard the Mac is working, whether the mic is live, the time, and a
/// focus timer. Read with public macOS APIs only.
struct Conditions: Equatable {
    var battery: Int? = nil          // percent; nil on desktops
    var onPower = false
    var pluggedInAt: Date? = nil     // when AC power appeared (for a short "charging" moment)
    var cpu: Double = 0              // 0…1 across all cores
    var micLive = false              // some app is recording (calls, meetings)
    var hour = 12
    var focusEnd: Date? = nil        // running focus session
    var breakEnd: Date? = nil        // the short break after one
    var claudeAsking = false         // a session needs you and you're not in the terminal
    var celebrateAt: Date? = nil     // a Claude turn or a focus session just finished
}

enum Everyday {
    static let lowBattery = 15
    static let hotCPU = 0.85
    static let chargingFor: TimeInterval = 5.5   // Bolt's plug-in animation runs ~4.5 s
    static let doneFor: TimeInterval = 10
    static let focusLength: TimeInterval = 25 * 60
    static let breakLength: TimeInterval = 5 * 60

    /// Picks Clawd's mood: Claude needing you beats everything, then things
    /// you'd want to know now (live mic, low battery), then the app's own mood.
    static func mood(base: ClawdView.Mood?, _ c: Conditions, now: Date = Date()) -> ClawdView.Mood {
        if c.claudeAsking { return .asking }
        if let d = c.celebrateAt, now.timeIntervalSince(d) < doneFor { return .done }
        if c.micLive { return base == .calling ? .calling : .meeting }   // Teams keeps Bao on calls
        if let b = c.battery, b <= lowBattery, !c.onPower { return .lowBattery }
        if let p = c.pluggedInAt, now.timeIntervalSince(p) < chargingFor { return .charging }
        if c.cpu >= hotCPU { return .hot }
        if let f = c.focusEnd, f > now { return .focus }
        if let b = c.breakEnd, b > now { return .focusBreak }
        if let b = base { return b }
        return c.hour >= 23 || c.hour < 5 ? .night : .idle
    }

    /// Fraction of the focus session left, for the tomato.
    static func focusLeft(_ c: Conditions, now: Date = Date()) -> CGFloat {
        guard let f = c.focusEnd else { return 0 }
        return CGFloat(max(0, min(1, f.timeIntervalSince(now) / focusLength)))
    }
}

/// Samples the Mac. Keep one instance; CPU usage is measured between calls.
final class SystemWatcher {
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var wasOnPower: Bool?

    /// Fills in battery, CPU, mic and hour; keeps the other fields of `c`.
    func sample(into c: inout Conditions, now: Date = Date()) {
        let (battery, onPower) = Self.power()
        c.battery = battery
        if let was = wasOnPower, !was, onPower { c.pluggedInAt = now }
        wasOnPower = onPower
        c.onPower = onPower
        c.cpu = cpuLoad()
        c.micLive = Self.micInUse()
        c.hour = Calendar.current.component(.hour, from: now)
    }

    private static func power() -> (Int?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, true) }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let ac = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (max > 0 ? cur * 100 / max : nil, ac)
        }
        return (nil, true)
    }

    private func cpuLoad() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)   // user + system + nice
        let total = busy + UInt64(t.2)                       // + idle
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total else { return 0 }
        return Double(busy - last.busy) / Double(total - last.total)
    }

    /// True while any app is using the default microphone.
    private static func micInUse() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
}
