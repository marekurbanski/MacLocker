import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Keep awake: stops the Mac from going to sleep when it is idle, even if System Settings says it
/// should - separately on the power adapter and on battery. Wi-Fi, VPN sessions, SSH and downloads
/// stay connected. (Closing the lid or choosing Sleep in the Apple menu still puts it to sleep.)
/// Works on its own: Enable / Disable (locking) doesn't change it.
/// The display still turns off, unless `keepDisplayOn` is set: then the display stays on and the
/// screen saver doesn't start while the screen is unlocked. On the lock screen it may turn off.
/// Optionally pings a host now and then, so idle VPN sessions don't time out.
final class SleepGuard {
    struct Status {
        var active = false
        var displayOn = false
        var onBattery = false
        var lastPing: (ok: Bool, time: Date)?
    }

    private var config: Config
    private var assertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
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

        // Not on the lock screen: after locking, the display can turn off as usual.
        let wantDisplay = status.active && config.keepDisplayOn && !Screen.isLocked
        if wantDisplay && !status.displayOn {
            let reason = "MacLocker: keep the display on" as CFString
            status.displayOn = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &displayAssertion) == kIOReturnSuccess
        } else if !wantDisplay && status.displayOn {
            IOPMAssertionRelease(displayAssertion)
            displayAssertion = 0
            status.displayOn = false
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
