import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Keep awake: stops the Mac from going to sleep when it is idle, even if System Settings says it
/// should - separately on the power adapter and on battery. The display can still turn off and the
/// screen still locks; only the computer keeps running, so Wi-Fi, VPN sessions, SSH and downloads
/// stay connected. (Closing the lid or choosing Sleep in the Apple menu still puts it to sleep.)
/// Optionally pings a host now and then, so idle VPN sessions don't time out.
final class SleepGuard {
    struct Status {
        var active = false
        var onBattery = false
        var lastPing: (ok: Bool, time: Date)?
    }

    private var config: Config
    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?
    private var lastPingStarted = Date.distantPast
    private var pinging = false
    private(set) var status = Status()

    init(config: Config) {
        self.config = config
    }

    func start() {
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func apply(_ newConfig: Config) {
        let hostChanged = newConfig.pingHost != config.pingHost
        config = newConfig
        if hostChanged {
            status.lastPing = nil
            lastPingStarted = .distantPast
        }
        update()
    }

    /// True when the Mac runs on battery (false on the power adapter and on desktops).
    static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPMBatteryPowerKey
    }

    private func update() {
        let battery = Self.onBattery
        status.onBattery = battery
        let want = battery ? config.keepAwakeOnBattery : config.keepAwakeOnAC

        if want && !status.active {
            let reason = "MacLocker: keep Wi-Fi and VPN connected" as CFString
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion) == kIOReturnSuccess {
                status.active = true
                Log.write("Keep awake: on (\(battery ? "battery" : "power adapter"))")
            }
        } else if !want && status.active {
            IOPMAssertionRelease(assertion)
            assertion = 0
            status.active = false
            Log.write("Keep awake: off (\(battery ? "battery" : "power adapter"))")
        }

        if status.active, !config.pingHost.isEmpty, !pinging,
           Date().timeIntervalSince(lastPingStarted) >= Double(config.pingInterval) {
            ping(config.pingHost)
        }
    }

    /// One ping, in the background. Only changes (ok -> failed, failed -> ok) go to the log.
    private func ping(_ host: String) {
        pinging = true
        lastPingStarted = Date()
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: host.contains(":") ? "/sbin/ping6" : "/sbin/ping")
            p.arguments = host.contains(":") ? ["-c", "1", "-q", host] : ["-c", "1", "-t", "3", "-q", host]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            var ok = false
            if (try? p.run()) != nil {
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if p.isRunning { p.terminate() } }
                p.waitUntilExit()
                ok = p.terminationStatus == 0
            }
            DispatchQueue.main.async {
                self.pinging = false
                if self.status.lastPing?.ok != ok {
                    Log.write("Ping \(host): \(ok ? "ok" : "no answer")")
                }
                self.status.lastPing = (ok, Date())
            }
        }
    }
}
