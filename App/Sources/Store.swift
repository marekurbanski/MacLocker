import Foundation

/// A Bluetooth device that keeps the Mac unlocked while it is near (watch, phone...).
struct Device: Codable, Equatable {
    enum Kind: String, Codable {
        /// Bluetooth LE: the signal of the device's broadcasts is measured, nothing connects.
        /// Apple Watch, iPhone, iPad, most new devices. `address` is the identifier macOS gives it.
        case le
        /// Classic Bluetooth paired with the Mac: MacLocker connects to read the signal.
        /// Android phones, watches and headphones. `address` is the MAC address.
        case classic
    }

    var name: String
    var address: String          // classic: a4-c3-f0-12-34-56, le: a UUID
    var enabled: Bool = true
    var kind: Kind = .classic

    init(name: String, address: String, enabled: Bool = true, kind: Kind = .classic) {
        self.name = name
        self.address = address
        self.enabled = enabled
        self.kind = kind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        address = try c.decode(String.self, forKey: .address)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .classic
    }

    /// Short text for lists: the MAC address, or "Bluetooth LE".
    var addressText: String { kind == .le ? "Bluetooth LE" : address }
}

/// All settings. Saved in .credentials/config.json.
struct Config: Codable, Equatable {
    var devices: [Device] = []
    /// Lock when the signal of every device is weaker than this (dBm, e.g. -75).
    var lockRSSI: Int = -75
    /// Unlock when the signal of any device is at least this strong (dBm, e.g. -65).
    var unlockRSSI: Int = -65
    /// How many checks in a row must say "away" before the screen is locked.
    var lockAfterChecks: Int = 2
    /// Seconds between checks.
    var checkInterval: Double = 3
    /// Type the password on the lock screen when a device comes back.
    var autoUnlock: Bool = true
    /// Unlock only when it was MacLocker that locked the screen.
    var unlockOnlyIfLockedByApp: Bool = true
    /// Don't lock for this many seconds after the screen was unlocked (by hand or by MacLocker).
    var unlockGraceSeconds: Int = 5
    /// Locking and unlocking on (Enable / Disable in the menu).
    var enabled: Bool = true
    /// Keep the Mac from sleeping when idle (Wi-Fi, VPN and downloads keep going), per power source.
    var keepAwakeOnAC: Bool = false
    var keepAwakeOnBattery: Bool = false
    /// While keeping the Mac awake: also keep the display on, so the screen saver doesn't start.
    var keepDisplayOn: Bool = false
    /// While keeping the Mac awake: ping this host now and then (keeps idle VPN sessions alive). "" = off.
    var pingHost: String = ""
    var pingInterval: Int = 60

    init() {}

    // Missing keys fall back to the defaults, so older or hand-written files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        devices = try c.decodeIfPresent([Device].self, forKey: .devices) ?? d.devices
        lockRSSI = try c.decodeIfPresent(Int.self, forKey: .lockRSSI) ?? d.lockRSSI
        unlockRSSI = try c.decodeIfPresent(Int.self, forKey: .unlockRSSI) ?? d.unlockRSSI
        lockAfterChecks = try c.decodeIfPresent(Int.self, forKey: .lockAfterChecks) ?? d.lockAfterChecks
        checkInterval = try c.decodeIfPresent(Double.self, forKey: .checkInterval) ?? d.checkInterval
        autoUnlock = try c.decodeIfPresent(Bool.self, forKey: .autoUnlock) ?? d.autoUnlock
        unlockOnlyIfLockedByApp = try c.decodeIfPresent(Bool.self, forKey: .unlockOnlyIfLockedByApp)
            ?? d.unlockOnlyIfLockedByApp
        unlockGraceSeconds = try c.decodeIfPresent(Int.self, forKey: .unlockGraceSeconds) ?? d.unlockGraceSeconds
        keepAwakeOnAC = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeOnAC) ?? d.keepAwakeOnAC
        keepAwakeOnBattery = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeOnBattery) ?? d.keepAwakeOnBattery
        keepDisplayOn = try c.decodeIfPresent(Bool.self, forKey: .keepDisplayOn) ?? d.keepDisplayOn
        pingHost = try c.decodeIfPresent(String.self, forKey: .pingHost) ?? d.pingHost
        pingInterval = try c.decodeIfPresent(Int.self, forKey: .pingInterval) ?? d.pingInterval
        if let on = try c.decodeIfPresent(Bool.self, forKey: .enabled) {
            enabled = on
        } else {
            // Files from the first 1.0 builds had "paused" instead.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            enabled = !(try legacy.decodeIfPresent(Bool.self, forKey: .paused) ?? false)
        }
        sanitize()
    }

    /// A host name or IP address (no spaces, can't start with "-").
    static func isValidHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, !host.hasPrefix("-") else { return host.isEmpty }
        return host.allSatisfy { $0.isLetter || $0.isNumber || ".-:_%".contains($0) }
    }

    private enum LegacyKeys: String, CodingKey { case paused }

    private enum CodingKeys: String, CodingKey {
        case devices, lockRSSI, unlockRSSI, lockAfterChecks, checkInterval, autoUnlock,
             unlockOnlyIfLockedByApp, unlockGraceSeconds, enabled,
             keepAwakeOnAC, keepAwakeOnBattery, keepDisplayOn, pingHost, pingInterval
    }

    mutating func sanitize() {
        lockRSSI = min(max(lockRSSI, -100), -30)
        unlockRSSI = min(max(unlockRSSI, lockRSSI), -30)
        lockAfterChecks = min(max(lockAfterChecks, 1), 20)
        checkInterval = min(max(checkInterval, 1), 60)
        unlockGraceSeconds = min(max(unlockGraceSeconds, 0), 600)
        pingInterval = min(max(pingInterval, 5), 3600)
        pingHost = pingHost.trimmingCharacters(in: .whitespaces)
        if !Config.isValidHost(pingHost) { pingHost = "" }
        for i in devices.indices where devices[i].kind == .classic {
            devices[i].address = Store.normalize(devices[i].address) ?? devices[i].address
        }
    }
}

/// The .credentials folder: config.json (devices, MAC addresses, levels) and password.
/// install.sh writes the folder's path into Info.plist (MLCredentialsFolder): .credentials in the
/// project folder, which git ignores. MACLOCKER_CREDENTIALS overrides it; without either,
/// ~/Library/Application Support/MacLocker/.credentials is used.
enum Store {
    static let folder: URL = {
        if let dir = ProcessInfo.processInfo.environment["MACLOCKER_CREDENTIALS"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        }
        if let dir = Bundle.main.object(forInfoDictionaryKey: "MLCredentialsFolder") as? String, !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("MacLocker/.credentials", isDirectory: true)
    }()

    static var configURL: URL { folder.appendingPathComponent("config.json") }
    static var passwordURL: URL { folder.appendingPathComponent("password") }

    static func ensureFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
    }

    static func loadConfig() -> Config {
        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return config
    }

    static func saveConfig(_ config: Config) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try writePrivate(try enc.encode(config), to: configURL)
    }

    /// The Mac login password, or nil when none is saved.
    static func loadPassword() -> String? {
        guard let data = try? Data(contentsOf: passwordURL),
              var text = String(data: data, encoding: .utf8) else { return nil }
        while text.hasSuffix("\n") || text.hasSuffix("\r") { text.removeLast() }
        return text.isEmpty ? nil : text
    }

    static func savePassword(_ password: String?) throws {
        if let password, !password.isEmpty {
            try writePrivate(Data(password.utf8), to: passwordURL)
        } else {
            try? FileManager.default.removeItem(at: passwordURL)
        }
    }

    /// Writes a file only the current user can read (folder 700, file 600).
    private static func writePrivate(_ data: Data, to url: URL) throws {
        ensureFolder()
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// "A4:C3:F0:12:34:56", "a4c3f0123456" -> "a4-c3-f0-12-34-56". nil if it isn't a MAC address.
    static func normalize(_ address: String) -> String? {
        let hex = address.lowercased().filter { $0.isHexDigit }
        let cleaned = address.lowercased().filter { !$0.isWhitespace }
        guard hex.count == 12, cleaned.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "-" }) else { return nil }
        var parts: [String] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            parts.append(String(hex[i..<j]))
            i = j
        }
        return parts.joined(separator: "-")
    }
}

/// A short event log: ~/Library/Logs/MacLocker.log (never contains the password).
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MacLocker.log")
    private static let queue = DispatchQueue(label: "maclocker.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func write(_ message: String) {
        queue.async {
            let line = "\(formatter.string(from: Date()))  \(message)\n"
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
                try? fm.removeItem(at: url.appendingPathExtension("old"))
                try? fm.moveItem(at: url, to: url.appendingPathExtension("old"))
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
