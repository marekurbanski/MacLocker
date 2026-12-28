import AppKit
import ServiceManagement

/// Menu bar app: shows how far your devices are and locks / unlocks the Mac.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let about = AboutWindow()
    private var settings: SettingsWindow?
    private var config = Store.loadConfig()
    private lazy var monitor = Monitor(config: config)
    private lazy var sleepGuard = SleepGuard(config: config)
    private let updater = Updater(name: "MacLocker", repo: "marekurbanski/MacLocker", script: "install.sh",
                                  environment: ["MACLOCKER_CREDENTIALS": Store.folder.path])

    func applicationDidFinishLaunching(_ notification: Notification) {
        Store.ensureFolder()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        StickyMenu.onChange = { [weak self] in self?.refreshMenuLines() }
        update(Monitor.Status())

        monitor.onUpdate = { [weak self] status in
            self?.update(status)
            self?.settings?.updateStatus(status)
        }
        monitor.start()
        sleepGuard.start()
        updater.isBusy = { Screen.isLocked }
        updater.onBlink = { [weak self] in self?.drawIcon() }
        updater.start()

        // First run: no devices yet - open the settings.
        if config.devices.isEmpty { openSettings() }
    }

    // MARK: Icon

    private var symbol = "lock.open"

    private func update(_ status: Monitor.Status) {
        let tip: String
        switch status.state {
        case .disabled:     (symbol, tip) = ("lock.slash", "MacLocker - locking is disabled")
        case .noDevices:    (symbol, tip) = ("lock.open", "MacLocker - no devices, open Settings to add one")
        case .bluetoothOff: (symbol, tip) = ("exclamationmark.triangle", "MacLocker - Bluetooth is off")
        case .near:         (symbol, tip) = ("lock.open.fill", "MacLocker - device near")
        case .inRange:      (symbol, tip) = ("lock.open", "MacLocker - device in range")
        case .away:         (symbol, tip) = ("lock.fill", "MacLocker - devices away")
        }
        drawIcon()
        statusItem.button?.toolTip = tip
    }

    /// The current icon; red when an update is waiting (the updater makes it blink).
    private func drawIcon() {
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MacLocker") {
            image.isTemplate = true
            statusItem.button?.image = updater.isRed
                ? Updater.tinted(image, .systemRed, description: "MacLocker - update available") : image
            statusItem.button?.title = ""
        } else {
            statusItem.button?.image = nil
            statusItem.button?.title = "ML"
        }
    }

    // MARK: Menu (rebuilt every time it opens; device lines refresh every 0.5 s while it's open)

    private var deviceLines: [(device: Device, item: NSMenuItem)] = []
    private var liveLines: [() -> Void] = []        // update the other lines that can change while it's open
    private var menuTimer: Timer?

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        deviceLines = []
        liveLines = []
        let status = monitor.status
        menu.addItem(live { $0.enabledLine })

        if config.devices.isEmpty {
            menu.addItem(disabled("No devices - add one in Settings"))
        }
        for device in config.devices {
            let reading = status.readings.first { $0.device.address == device.address }?.reading
            let item = disabled(deviceLine(device, reading))
            deviceLines.append((device, item))
            menu.addItem(item)
        }
        if let note = status.note { menu.addItem(disabled("⚠︎ " + note)) }

        menu.addItem(.separator())
        menu.addItem(StickyMenuItem(self.config.enabled ? "Disable" : "Enable", key: "e") { [weak self] in
            guard let self else { return }
            self.config.enabled.toggle()
            self.save()
        })
        menu.addItem(ClosureMenuItem("Lock Now", key: "l") { [weak self] in self?.monitor.lockNow() })
        menu.addItem(keepAwakeMenu())

        menu.addItem(.separator())
        let devicesItem = NSMenuItem(title: "Devices", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (i, device) in config.devices.enumerated() {
            sub.addItem(StickyMenuItem(device.name, isOn: { [weak self] in
                guard let self, i < self.config.devices.count else { return false }
                return self.config.devices[i].enabled
            }) { [weak self] in
                guard let self, i < self.config.devices.count else { return }
                self.config.devices[i].enabled.toggle()
                self.save()
            })
        }
        if !config.devices.isEmpty { sub.addItem(.separator()) }
        sub.addItem(ClosureMenuItem("Add Device…") { [weak self] in self?.openSettings(addDevice: true) })
        if !config.devices.isEmpty {
            let remove = NSMenuItem(title: "Remove", action: nil, keyEquivalent: "")
            let removeMenu = NSMenu()
            for device in config.devices {
                removeMenu.addItem(ClosureMenuItem(device.name) { [weak self] in self?.confirmRemove(device) })
            }
            remove.submenu = removeMenu
            sub.addItem(remove)
        }
        devicesItem.submenu = sub
        menu.addItem(devicesItem)
        menu.addItem(ClosureMenuItem("Settings…", key: ",") { [weak self] in self?.openSettings() })
        menu.addItem(ClosureMenuItem("Open Credentials Folder") { NSWorkspace.shared.open(Store.folder) })
        menu.addItem(ClosureMenuItem("Show Log") {
            if FileManager.default.fileExists(atPath: Log.url.path) { NSWorkspace.shared.open(Log.url) }
        })

        menu.addItem(.separator())
        menu.addItem(StickyMenuItem("Launch at Login", isOn: { SMAppService.mainApp.status == .enabled }) { [weak self] in
            self?.toggleLaunchAtLogin()
        })
        updater.addMenuItems(to: menu)
        menu.addItem(ClosureMenuItem("About MacLocker") { [weak self] in self?.about.show() })
        menu.addItem(ClosureMenuItem("Quit MacLocker", key: "q") { NSApp.terminate(nil) })
    }

    /// Keep Awake doesn't depend on Enable / Disable - says so when only locking is off.
    private var enabledLine: String {
        if config.enabled { return "MacLocker is enabled" }
        let g = sleepGuard.status
        if g.active { return "Locking is disabled - Keep Awake is on" }
        guard config.keepAwakeOnAC || config.keepAwakeOnBattery else { return "Locking is disabled" }
        return "Locking is disabled - Keep Awake is off on \(g.onBattery ? "battery" : "the power adapter")"
    }

    /// Keep Awake ▸ On Power Adapter / On Battery / No Screen Saver, plus what it does right now.
    private func keepAwakeMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        keepLive(item) { $0.sleepGuard.status.active ? "Keep Awake (on now)" : "Keep Awake" }
        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.addItem(option("On Power Adapter", \.keepAwakeOnAC))
        sub.addItem(option("On Battery", \.keepAwakeOnBattery))
        sub.addItem(.separator())
        sub.addItem(option("Keep Display On (No Screen Saver)", \.keepDisplayOn) { $0.keepAwakeOnAC || $0.keepAwakeOnBattery })
        sub.addItem(.separator())
        sub.addItem(live {
            let g = $0.sleepGuard.status
            return "Now on \(g.onBattery ? "battery" : "power adapter"): " + (g.active ? "the Mac won't sleep" : "normal sleep")
        })
        if !config.pingHost.isEmpty {
            sub.addItem(live {
                let g = $0.sleepGuard.status
                let line = "Ping \($0.config.pingHost) every \($0.config.pingInterval) s"
                if !g.active { return line + " (only while keeping awake)" }
                return line + (g.lastPing.map { $0.ok ? " - ok" : " - no answer" } ?? "")
            })
        }
        sub.addItem(live {
            let g = $0.sleepGuard.status
            if g.displayOn { return "The display stays on until the screen is locked" }
            if $0.config.keepDisplayOn && !g.active {
                return "⚠︎ The display will turn off - turn on \"\(g.onBattery ? "On Battery" : "On Power Adapter")\" above"
            }
            return "The display still turns off and locks"
        })
        item.submenu = sub
        return item
    }

    /// A setting that can be changed without closing the menu.
    private func option(_ title: String, _ setting: WritableKeyPath<Config, Bool>,
                        availableWhen: @escaping (Config) -> Bool = { _ in true }) -> NSMenuItem {
        StickyMenuItem(title, isOn: { [weak self] in self?.config[keyPath: setting] ?? false },
                       isAvailable: { [weak self] in self.map { availableWhen($0.config) } ?? false }) { [weak self] in
            self?.config[keyPath: setting].toggle()
            self?.save()
        }
    }

    /// A line of information that is kept up to date while the menu is open.
    private func live(_ text: @escaping (AppDelegate) -> String) -> NSMenuItem {
        let item = disabled("")
        keepLive(item, text)
        return item
    }

    private func keepLive(_ item: NSMenuItem, _ text: @escaping (AppDelegate) -> String) {
        let update = { [weak self, weak item] in
            guard let self, let item else { return }
            let new = text(self)
            if item.title != new { item.title = new }
        }
        update()
        liveLines.append(update)
    }

    func menuWillOpen(_ menu: NSMenu) {
        monitor.setPreviewing(true)
        menuTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshMenuLines() }
        RunLoop.main.add(timer, forMode: .common)   // .common: keeps firing while the menu is open
        menuTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        menuTimer?.invalidate()
        menuTimer = nil
        if settings?.isOpen != true { monitor.setPreviewing(false) }
    }

    private func refreshMenuLines() {
        liveLines.forEach { $0() }
        let live = monitor.previewReadings(for: deviceLines.map(\.device))
        for (device, item) in deviceLines {
            item.title = deviceLine(device, live[device.address])
        }
    }

    private func deviceLine(_ device: Device, _ reading: Reading?) -> String {
        var line = "  \(device.name): "
        if !device.enabled { line += "off" }
        else { line += reading.map(describe) ?? "checking…" }
        return line
    }

    private func describe(_ r: Reading) -> String {
        switch r {
        case .signal(let v) where v >= config.unlockRSSI: return "\(v) dBm - near"
        case .signal(let v) where v >= config.lockRSSI: return "\(v) dBm - in range"
        case .signal(let v): return "\(v) dBm - away"
        case .connectedNoSignal: return "connected"
        case .outOfRange: return "out of range"
        }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: Actions

    private func save() {
        config.sanitize()
        do {
            try Store.saveConfig(config)
        } catch {
            StickyMenu.whenClosed { [weak self] in self?.alert("Couldn't save the settings", error.localizedDescription) }
        }
        monitor.apply(config)
        sleepGuard.apply(config)
    }

    private func openSettings(addDevice: Bool = false) {
        let window = settings ?? SettingsWindow()
        settings = window
        window.onSave = { [weak self] newConfig in
            guard let self else { return }
            var c = newConfig
            c.enabled = self.config.enabled   // Enable / Disable is set in the menu
            self.config = c
            self.save()
        }
        window.preview = { [weak self] devices in self?.monitor.previewReadings(for: devices) ?? [:] }
        window.onPreviewChange = { [weak self] on in self?.monitor.setPreviewing(on) }
        window.open(config: config, status: monitor.status, addDevice: addDevice)
    }

    private func confirmRemove(_ device: Device) {
        activate()
        let a = NSAlert()
        a.messageText = "Remove \"\(device.name)\"?"
        a.informativeText = "MacLocker will stop watching this device. It stays paired with the Mac."
        a.addButton(withTitle: "Remove")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        config.devices.removeAll { $0.address == device.address }
        save()
    }

    private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            StickyMenu.whenClosed { [weak self] in
                self?.alert("Couldn't change Launch at Login", error.localizedDescription
                            + "\n\nYou can also add MacLocker in System Settings > General > Login Items.")
            }
        }
    }

    private func alert(_ title: String, _ text: String) {
        activate()
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private func activate() {
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
