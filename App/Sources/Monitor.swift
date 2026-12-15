import Foundation
import IOBluetooth

/// Checks the devices every few seconds and locks / unlocks the screen.
///
/// - Away: no enabled device has a signal of at least `lockRSSI` for `lockAfterChecks` checks in a row
///   -> lock. Never within `unlockGraceSeconds` after the screen was unlocked.
/// - Near: any enabled device has a signal of at least `unlockRSSI` -> unlock (if allowed and a
///   password is saved). Two levels give a dead zone in between, so the Mac doesn't flip back and forth.
final class Monitor {
    enum State { case disabled, noDevices, bluetoothOff, near, inRange, away }

    struct Status {
        var state: State = .noDevices
        var readings: [(device: Device, reading: Reading)] = []
        var note: String?             // a problem worth showing in the menu
    }

    /// Called on the main thread after every check.
    var onUpdate: ((Status) -> Void)?
    private(set) var status = Status()

    private let queue = DispatchQueue(label: "maclocker.monitor")
    // Enable / Disable is read right before every lock / unlock, so it works at once,
    // even in the middle of a check.
    private let flagLock = NSLock()
    private var enabledNow: Bool
    private var isEnabled: Bool {
        flagLock.lock(); defer { flagLock.unlock() }
        return enabledNow
    }
    // Everything below is used on `queue` only.
    private var config: Config
    private var awayCount = 0
    private var lockedByApp = false
    private var wasLocked = false
    private var lastUnlock: Date?
    private var unlockAttempts = 0
    private var lastUnlockAttempt: Date?
    private var loggedState: State?
    private var previewing = false

    init(config: Config) {
        self.config = config
        self.enabledNow = config.enabled
    }

    func start() {
        // Notice unlocking as soon as it happens (for the "don't lock after unlocking" time).
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.noticeScreenChanges() }
        }
        queue.async {
            self.wasLocked = Screen.isLocked
            Log.write("MacLocker started")
            self.updateLEScanning()
            self.tick()
        }
    }

    func apply(_ newConfig: Config) {
        flagLock.lock()
        enabledNow = newConfig.enabled
        flagLock.unlock()
        queue.async {
            if newConfig.enabled != self.config.enabled { Log.write(newConfig.enabled ? "Enabled" : "Disabled") }
            self.config = newConfig
            self.awayCount = 0
            self.updateLEScanning()
        }
    }

    /// "Lock Now" from the menu: counts as locking by hand (no auto-unlock unless allowed for all locks).
    func lockNow() {
        queue.async {
            self.lockedByApp = false
            self.wasLocked = true
            Screen.lock()
            Log.write("Locked from the menu")
        }
    }

    // MARK: Live preview (menu or Settings open)

    /// While the menu or Settings is open, the signal is shown every 0.5 s. Bluetooth LE values come
    /// straight from the broadcasts; classic devices show their signal only while connected
    /// (the preview never connects). Nothing is locked or unlocked because of the preview.
    func setPreviewing(_ on: Bool) {
        queue.async {
            self.previewing = on
            self.updateLEScanning()
        }
    }

    /// Current signal of every device, for display only. Call on the main thread.
    func previewReadings(for devices: [Device]) -> [String: Reading] {
        var result: [String: Reading] = [:]
        for d in devices {
            switch d.kind {
            case .le:
                result[d.address] = BLEScanner.shared.reading(d.address)
            case .classic:
                if let peek = Bluetooth.peek(d.address) {
                    result[d.address] = peek
                } else if let last = status.readings.first(where: { $0.device.address == d.address })?.reading {
                    result[d.address] = last
                }
            }
        }
        return result
    }

    /// Bluetooth LE scanning runs only when needed (and the scanner is created only then).
    private var leStarted = false
    private func updateLEScanning() {
        let needed = previewing || (config.enabled && config.devices.contains { $0.enabled && $0.kind == .le })
        guard needed || leStarted else { return }
        leStarted = true
        BLEScanner.shared.setMonitoring(needed)
    }

    // MARK: The check loop

    private func tick() {
        let started = Date()
        check()
        let wait = max(0.5, config.checkInterval - Date().timeIntervalSince(started))
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in self?.tick() }
    }

    private func check() {
        noticeScreenChanges()
        var s = Status()

        let devices = config.devices.filter(\.enabled)
        if !isEnabled {
            s.state = .disabled
        } else if devices.isEmpty {
            s.state = .noDevices
        } else if !Bluetooth.isPoweredOn {
            s.state = .bluetoothOff
            s.note = "Bluetooth is off - MacLocker can't see your devices"
        } else {
            var readings: [(Device, Reading)] = []
            for d in devices {
                if !isEnabled { break }
                readings.append((d, d.kind == .le ? BLEScanner.shared.reading(d.address) : Bluetooth.read(d.address)))
            }
            if !isEnabled {
                s.state = .disabled
            } else {
                s.readings = readings
                decide(readings, into: &s)
            }
        }

        if s.state != loggedState {
            loggedState = s.state
            let detail = s.readings.map { "\($0.device.name): \($0.reading.text)" }.joined(separator: ", ")
            Log.write("State: \(s.state)" + (detail.isEmpty ? "" : " (\(detail))"))
        }
        let result = s
        DispatchQueue.main.async {
            self.status = result
            self.onUpdate?(result)
        }
    }

    private func decide(_ readings: [(Device, Reading)], into s: inout Status) {
        var best: Int?
        var connectedNoSignal = false
        for (_, r) in readings {
            switch r {
            case .signal(let v): best = max(best ?? v, v)
            case .connectedNoSignal: connectedNoSignal = true
            case .outOfRange: break
            }
        }
        let inRange = connectedNoSignal || (best ?? -999) >= config.lockRSSI
        let near = (best ?? -999) >= config.unlockRSSI
        awayCount = inRange ? 0 : awayCount + 1
        s.state = near ? .near : (inRange ? .inRange : .away)

        // Reading can take a few seconds: look at the screen and at Enable / Disable again right before acting.
        noticeScreenChanges()
        let locked = Screen.isLocked
        guard isEnabled else { return }
        let inGrace = lastUnlock.map { Date().timeIntervalSince($0) < Double(config.unlockGraceSeconds) } ?? false

        if !locked && awayCount >= config.lockAfterChecks && !inGrace {
            Screen.lock()
            lockedByApp = true
            wasLocked = true
            unlockAttempts = 0
            Log.write("Locked - devices away (\(readings.map { "\($0.0.name): \($0.1.text)" }.joined(separator: ", ")))")
        } else if locked && near && config.autoUnlock && (lockedByApp || !config.unlockOnlyIfLockedByApp) {
            tryUnlock(&s)
        }
    }

    private func tryUnlock(_ s: inout Status) {
        guard let password = Store.loadPassword() else {
            s.note = "No password saved - auto-unlock is off"
            return
        }
        guard Screen.hasAccessibility else {
            s.note = "Allow MacLocker in Accessibility to unlock"
            return
        }
        if let last = lastUnlockAttempt, Date().timeIntervalSince(last) < 20 { return }
        guard unlockAttempts < 2 else {
            s.note = "Unlock didn't work - check the password in Settings"
            return
        }
        unlockAttempts += 1
        lastUnlockAttempt = Date()
        Log.write("Device near - unlocking (attempt \(unlockAttempts))")
        _ = Screen.unlock(password: password)
        if unlockAttempts >= 2 && Screen.isLocked {
            Log.write("Still locked after 2 attempts - not trying again until you unlock by hand")
        }
    }

    /// Notices locking / unlocking done by hand.
    private func noticeScreenChanges() {
        let locked = Screen.isLocked
        defer { wasLocked = locked }
        if wasLocked && !locked {
            let byApp = lastUnlockAttempt.map { Date().timeIntervalSince($0) < 20 } ?? false
            Log.write((byApp ? "Unlocked by MacLocker" : "Unlocked")
                      + (config.unlockGraceSeconds > 0 ? " - no locking for \(config.unlockGraceSeconds) s" : ""))
            lastUnlock = Date()
            awayCount = 0
            lockedByApp = false
            unlockAttempts = 0
            lastUnlockAttempt = nil
        } else if !wasLocked && locked {
            lockedByApp = false   // locked by hand, by the lid or the screen saver
            Log.write("Locked (not by MacLocker)")
        }
    }
}
