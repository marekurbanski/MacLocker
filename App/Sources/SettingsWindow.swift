import AppKit

/// Settings: devices, signal levels, timing, password and permissions.
final class SettingsWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    var onSave: ((Config) -> Void)?
    /// Live signal for the table (every 0.5 s while the window is open).
    var preview: (([Device]) -> [String: Reading])?
    var onPreviewChange: ((Bool) -> Void)?
    var isOpen: Bool { window?.isVisible ?? false }
    private var previewTimer: Timer?

    private var window: NSWindow!
    private var config = Config()
    private var readings: [String: Reading] = [:]

    private let table = NSTableView()
    private let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let lockSlider = NSSlider(value: -75, minValue: -100, maxValue: -30, target: nil, action: nil)
    private let unlockSlider = NSSlider(value: -65, minValue: -100, maxValue: -30, target: nil, action: nil)
    private let lockLabel = NSTextField(labelWithString: "")
    private let unlockLabel = NSTextField(labelWithString: "")
    private let signalLabel = NSTextField(labelWithString: "")
    private let checksStepper = NSStepper()
    private let checksLabel = NSTextField(labelWithString: "")
    private let graceField = NSTextField()
    private let keepACBox = NSButton(checkboxWithTitle: "Don't let the Mac sleep on the power adapter", target: nil, action: nil)
    private let keepBatteryBox = NSButton(checkboxWithTitle: "Don't let the Mac sleep on battery", target: nil, action: nil)
    private let keepDisplayBox = NSButton(checkboxWithTitle: "Then also keep the display on (no screen saver)", target: nil, action: nil)
    private let pingField = NSTextField()
    private let pingIntervalField = NSTextField()
    private let graceStepper = NSStepper()
    private let intervalPopup = NSPopUpButton()
    private let autoUnlockBox = NSButton(checkboxWithTitle: "Unlock automatically when a device comes back",
                                         target: nil, action: nil)
    private let onlyOwnLocksBox = NSButton(checkboxWithTitle: "Only if MacLocker locked the screen",
                                           target: nil, action: nil)
    private let passwordField = NSSecureTextField()
    private let accessLabel = NSTextField(labelWithString: "")
    private let accessButton = NSButton(title: "Open Settings", target: nil, action: nil)
    private let intervals: [Double] = [2, 3, 5, 10, 15]
    private var adder: AddDeviceWindow?
    private let addedHint = NSTextField(labelWithString: "Click Save to start watching the new device.")

    // MARK: Showing

    func open(config: Config, status: Monitor.Status, addDevice: Bool) {
        if window == nil { build() }
        if !window.isVisible {
            self.config = config
            passwordField.stringValue = Store.loadPassword() ?? ""
            addedHint.isHidden = true
            fillControls()
            window.center()
        }
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        updateStatus(status)
        startPreview()
        refreshPreview()
        if addDevice { addDeviceClicked() }
    }

    private func startPreview() {
        guard previewTimer == nil else { return }
        onPreviewChange?(true)
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshPreview() }
        RunLoop.main.add(timer, forMode: .common)
        previewTimer = timer
    }

    func windowWillClose(_ notification: Notification) {
        previewTimer?.invalidate()
        previewTimer = nil
        onPreviewChange?(false)
    }

    private func refreshPreview() {
        guard let preview else { return }
        let live = preview(config.devices)
        readings.merge(live) { _, new in new }
        for row in 0..<min(table.numberOfRows, config.devices.count) {
            if let cell = table.view(atColumn: 3, row: row, makeIfNecessary: false) as? NSTextField {
                cell.stringValue = readings[config.devices[row].address]?.text ?? "-"
            }
        }
        showStrongest(config.devices.filter(\.enabled).compactMap { readings[$0.address] })
    }

    private func showStrongest(_ values: [Reading]) {
        let best = values.compactMap { r -> Int? in
            if case .signal(let v) = r { return v } else { return nil }
        }.max()
        signalLabel.stringValue = best.map { "Strongest signal now: \($0) dBm" }
            ?? (values.isEmpty ? "Strongest signal now: -" : "Strongest signal now: no signal")
    }

    /// Live signal values while the window is open.
    func updateStatus(_ status: Monitor.Status) {
        guard let window, window.isVisible else { return }
        readings = Dictionary(status.readings.map { ($0.device.address, $0.reading) }, uniquingKeysWith: { a, _ in a })
        let selected = table.selectedRowIndexes
        table.reloadData()
        table.selectRowIndexes(selected, byExtendingSelection: false)
        if preview == nil { showStrongest(status.readings.map(\.reading)) }
        updateAccessibility()
    }

    // MARK: Building the window

    private func build() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "MacLocker Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self

        // Devices table
        for (id, title, width) in [("on", "On", 30.0), ("name", "Name", 165.0),
                                   ("address", "Address", 145.0), ("signal", "Signal", 130.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = width
            table.addTableColumn(col)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = 22
        table.allowsMultipleSelection = false
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 120).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 510).isActive = true

        let addButton = NSButton(title: "Add Device…", target: self, action: #selector(addDeviceClicked))
        removeButton.target = self
        removeButton.action = #selector(removeClicked)
        addedHint.textColor = .systemOrange
        addedHint.isHidden = true
        let deviceButtons = row([addButton, removeButton, addedHint])

        // Levels
        for s in [lockSlider, unlockSlider] {
            s.target = self
            s.action = #selector(slidersChanged(_:))
            s.isContinuous = true
            s.translatesAutoresizingMaskIntoConstraints = false
            s.widthAnchor.constraint(equalToConstant: 260).isActive = true
        }
        signalLabel.textColor = .secondaryLabelColor
        let levelsHelp = help("Signal is in dBm: -40 is very close, -90 is far. Watch \"Strongest signal now\" "
            + "while you walk away to find good values. Keep the unlock level higher than the lock level.")

        // Timing
        checksStepper.minValue = 1
        checksStepper.maxValue = 20
        checksStepper.increment = 1
        checksStepper.target = self
        checksStepper.action = #selector(timingChanged)
        let fmt = NumberFormatter()
        fmt.minimum = 0
        fmt.maximum = 600
        fmt.allowsFloats = false
        graceField.formatter = fmt
        graceField.alignment = .right
        graceField.translatesAutoresizingMaskIntoConstraints = false
        graceField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        graceField.target = self
        graceField.action = #selector(graceTyped)
        graceStepper.minValue = 0
        graceStepper.maxValue = 600
        graceStepper.increment = 1
        graceStepper.valueWraps = false
        graceStepper.target = self
        graceStepper.action = #selector(graceStepped)
        for box in [keepACBox, keepBatteryBox] {
            box.target = self
            box.action = #selector(keepBoxChanged)
        }
        pingField.placeholderString = "optional, e.g. 10.0.0.1"
        pingField.translatesAutoresizingMaskIntoConstraints = false
        pingField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let pingFmt = NumberFormatter()
        pingFmt.minimum = 5
        pingFmt.maximum = 3600
        pingFmt.allowsFloats = false
        pingIntervalField.formatter = pingFmt
        pingIntervalField.alignment = .right
        pingIntervalField.translatesAutoresizingMaskIntoConstraints = false
        pingIntervalField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        let keepHelp = help("Keeps the computer running when it's idle, even if System Settings says it should sleep, "
            + "so Wi-Fi, VPN and SSH sessions stay connected. Works also when locking is disabled in the menu. "
            + "The display still turns off and the screen still locks, unless you also keep the display on: then the "
            + "screen saver doesn't start and an unlocked Mac doesn't lock by itself when idle (MacLocker still locks it "
            + "when you walk away, if locking is enabled). Closing the lid still puts the Mac to sleep. "
            + "Ping (optional) sends one ping now and then while the Mac is kept awake, so an idle VPN doesn't drop - use an address inside your VPN.")
        intervalPopup.addItems(withTitles: intervals.map { "\(Int($0)) s" })
        intervalPopup.target = self
        intervalPopup.action = #selector(timingChanged)

        // Unlocking
        autoUnlockBox.target = self
        autoUnlockBox.action = #selector(unlockBoxChanged)
        passwordField.placeholderString = "your Mac login password"
        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.widthAnchor.constraint(equalToConstant: 260).isActive = true
        let passwordHelp = help("Needed only for unlocking. It is saved in \(Store.passwordURL.path) "
            + "(only your user can read it). MacLocker types it on the lock screen, never anywhere else.")
        accessButton.target = self
        accessButton.action = #selector(accessClicked)

        let devicesTab = grid([
            [header("Devices"), NSGridCell.emptyContentView],
            [scroll],
            [deviceButtons],
            [header("Signal levels"), NSGridCell.emptyContentView],
            [label("Lock when weaker than:"), row([lockSlider, lockLabel])],
            [label("Unlock when stronger than:"), row([unlockSlider, unlockLabel])],
            [NSGridCell.emptyContentView, signalLabel],
            [levelsHelp],
        ], wide: [1, 2, 7], headers: [0, 3])
        let lockingTab = grid([
            [header("Timing"), NSGridCell.emptyContentView],
            [label("Check every:"), intervalPopup],
            [label("Lock after:"), row([checksStepper, checksLabel])],
            [label("After unlocking:"), row([NSTextField(labelWithString: "don't lock for"), graceField,
                                             graceStepper, NSTextField(labelWithString: "seconds")])],
            [header("Unlocking"), NSGridCell.emptyContentView],
            [autoUnlockBox],
            [onlyOwnLocksBox],
            [label("Password:"), passwordField],
            [passwordHelp],
            [label("Accessibility:"), row([accessLabel, accessButton])],
        ], wide: [5, 6, 8], headers: [0, 4])
        let awakeTab = grid([
            [header("Keep the Mac awake"), NSGridCell.emptyContentView],
            [keepACBox],
            [keepBatteryBox],
            [keepDisplayBox],
            [label("Ping:"), row([pingField, NSTextField(labelWithString: "every"), pingIntervalField,
                                  NSTextField(labelWithString: "seconds")])],
            [keepHelp],
        ], wide: [1, 2, 3, 5], headers: [0])

        let tabs = NSTabView()
        let pages: [(String, NSView)] = [("Devices", devicesTab), ("Locking", lockingTab), ("Keep Awake", awakeTab)]
        var maxSize = NSSize.zero
        for (_, page) in pages {
            let size = page.fittingSize
            maxSize = NSSize(width: max(maxSize.width, size.width), height: max(maxSize.height, size.height))
        }
        for (title, page) in pages {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            let holder = NSView()
            page.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(page)
            NSLayoutConstraint.activate([
                page.topAnchor.constraint(equalTo: holder.topAnchor, constant: 16),
                page.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 18),
            ])
            item.view = holder
            tabs.addTabViewItem(item)
        }
        tabs.translatesAutoresizingMaskIntoConstraints = false
        tabs.widthAnchor.constraint(equalToConstant: maxSize.width + 50).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: maxSize.height + 70).isActive = true

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Save", target: self, action: #selector(saveClicked))
        save.keyEquivalent = "\r"
        let buttons = row([NSView(), cancel, save])

        let stack = NSStackView(views: [tabs, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 20, bottom: 20, right: 20)
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    private func fillControls() {
        lockSlider.integerValue = config.lockRSSI
        unlockSlider.integerValue = config.unlockRSSI
        checksStepper.integerValue = config.lockAfterChecks
        graceField.integerValue = config.unlockGraceSeconds
        graceStepper.integerValue = config.unlockGraceSeconds
        keepACBox.state = config.keepAwakeOnAC ? .on : .off
        keepBatteryBox.state = config.keepAwakeOnBattery ? .on : .off
        keepDisplayBox.state = config.keepDisplayOn ? .on : .off
        keepBoxChanged()
        pingField.stringValue = config.pingHost
        pingIntervalField.integerValue = config.pingInterval
        let idx = intervals.firstIndex(of: config.checkInterval)
            ?? intervals.enumerated().min { abs($0.1 - config.checkInterval) < abs($1.1 - config.checkInterval) }!.0
        intervalPopup.selectItem(at: idx)
        autoUnlockBox.state = config.autoUnlock ? .on : .off
        onlyOwnLocksBox.state = config.unlockOnlyIfLockedByApp ? .on : .off
        table.reloadData()
        updateLabels()
        unlockBoxChanged()
        updateAccessibility()
    }

    private func updateLabels() {
        lockLabel.stringValue = "\(lockSlider.integerValue) dBm"
        unlockLabel.stringValue = "\(unlockSlider.integerValue) dBm"
        let checks = checksStepper.integerValue
        let secs = Int(Double(checks) * intervals[max(0, intervalPopup.indexOfSelectedItem)])
        checksLabel.stringValue = "\(checks) check\(checks == 1 ? "" : "s") in a row (about \(secs) s)"
        removeButton.isEnabled = table.selectedRow >= 0
    }

    private func updateAccessibility() {
        if Screen.hasAccessibility {
            accessLabel.stringValue = "allowed ✓"
            accessLabel.textColor = .secondaryLabelColor
            accessButton.isHidden = true
        } else {
            accessLabel.stringValue = "needed to type the password"
            accessLabel.textColor = .systemOrange
            accessButton.isHidden = false
        }
    }

    // MARK: Actions

    @objc private func slidersChanged(_ sender: NSSlider) {
        // Keep unlock >= lock.
        if sender === lockSlider, unlockSlider.integerValue < lockSlider.integerValue {
            unlockSlider.integerValue = lockSlider.integerValue
        } else if sender === unlockSlider, lockSlider.integerValue > unlockSlider.integerValue {
            lockSlider.integerValue = unlockSlider.integerValue
        }
        updateLabels()
    }

    @objc private func timingChanged() { updateLabels() }

    @objc private func graceTyped() { graceStepper.integerValue = graceField.integerValue }

    @objc private func graceStepped() { graceField.integerValue = graceStepper.integerValue }

    @objc private func unlockBoxChanged() {
        let on = autoUnlockBox.state == .on
        onlyOwnLocksBox.isEnabled = on
        passwordField.isEnabled = on
    }

    /// Keeping the display on is part of Keep Awake: it needs one of the power options.
    @objc private func keepBoxChanged() {
        keepDisplayBox.isEnabled = keepACBox.state == .on || keepBatteryBox.state == .on
    }

    @objc private func accessClicked() {
        Screen.askForAccessibility()
        Screen.openAccessibilitySettings()
    }

    @objc private func removeClicked() {
        let row = table.selectedRow
        guard row >= 0, row < config.devices.count else { return }
        config.devices.remove(at: row)
        table.reloadData()
        updateLabels()
    }

    @objc private func cancelClicked() { window.close() }

    @objc private func saveClicked() {
        window.makeFirstResponder(nil)   // finish editing a name
        config.lockRSSI = lockSlider.integerValue
        config.unlockRSSI = unlockSlider.integerValue
        config.lockAfterChecks = checksStepper.integerValue
        config.checkInterval = intervals[max(0, intervalPopup.indexOfSelectedItem)]
        config.unlockGraceSeconds = max(0, min(600, graceField.integerValue))
        let host = pingField.stringValue.trimmingCharacters(in: .whitespaces)
        guard Config.isValidHost(host) else {
            let a = NSAlert()
            a.messageText = "\"\(host)\" isn't a host name or IP address"
            a.runModal()
            return
        }
        config.keepAwakeOnAC = keepACBox.state == .on
        config.keepAwakeOnBattery = keepBatteryBox.state == .on
        config.keepDisplayOn = keepDisplayBox.state == .on
        config.pingHost = host
        config.pingInterval = max(5, min(3600, pingIntervalField.integerValue))
        config.autoUnlock = autoUnlockBox.state == .on
        config.unlockOnlyIfLockedByApp = onlyOwnLocksBox.state == .on
        config.sanitize()

        let password = passwordField.stringValue
        do {
            if password != (Store.loadPassword() ?? "") { try Store.savePassword(password) }
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        if config.autoUnlock && !password.isEmpty && !Screen.hasAccessibility {
            Screen.askForAccessibility()
        }
        onSave?(config)
        window.close()
    }

    // MARK: Add device

    @objc private func addDeviceClicked() {
        guard adder == nil else { return }
        let sheet = AddDeviceWindow(existing: config.devices)
        adder = sheet
        sheet.begin(on: window) { [weak self] device in
            guard let self else { return }
            self.adder = nil
            guard let device, !self.config.devices.contains(where: { $0.address == device.address }) else { return }
            self.config.devices.append(device)
            self.table.reloadData()
            self.updateLabels()
            self.addedHint.isHidden = false
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { config.devices.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard row < config.devices.count, let id = column?.identifier.rawValue else { return nil }
        let device = config.devices[row]
        switch id {
        case "on":
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(enabledToggled(_:)))
            box.state = device.enabled ? .on : .off
            box.tag = row
            return box
        case "name":
            let field = NSTextField(string: device.name)
            field.isBordered = false
            field.drawsBackground = false
            field.tag = row
            field.target = self
            field.action = #selector(nameEdited(_:))
            return field
        case "address":
            let label = NSTextField(labelWithString: device.addressText)
            label.toolTip = device.address
            return label
        default:
            return NSTextField(labelWithString: readings[device.address]?.text ?? "-")
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateLabels() }

    @objc private func enabledToggled(_ sender: NSButton) {
        guard sender.tag < config.devices.count else { return }
        config.devices[sender.tag].enabled = sender.state == .on
    }

    @objc private func nameEdited(_ sender: NSTextField) {
        guard sender.tag < config.devices.count else { return }
        let name = sender.stringValue.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { config.devices[sender.tag].name = name }
    }

    // MARK: Helpers

    private func grid(_ rows: [[NSView]], wide: [Int], headers: [Int]) -> NSGridView {
        let g = NSGridView(views: rows)
        g.rowSpacing = 8
        g.columnSpacing = 10
        g.column(at: 0).xPlacement = .trailing
        for r in wide + headers {
            g.row(at: r).mergeCells(in: NSRange(location: 0, length: 2))
            g.cell(atColumnIndex: 0, rowIndex: r).xPlacement = .leading
        }
        for r in headers where r > 0 { g.row(at: r).topPadding = 8 }
        return g
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private func header(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .boldSystemFont(ofSize: 13)
        return l
    }

    private func help(_ text: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        l.preferredMaxLayoutWidth = 510
        return l
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal
        s.spacing = 8
        return s
    }
}
