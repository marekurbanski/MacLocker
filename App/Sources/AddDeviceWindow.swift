import AppKit

/// "Add Device" sheet: nearby Bluetooth LE devices (Apple Watch, iPhone...) with their signal, updated
/// every second, plus classic devices paired with the Mac. Hold your device next to the Mac - it
/// should be at the top of the list.
final class AddDeviceWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private struct Row {
        let device: Device
        let signal: String
    }

    private let panel: NSPanel
    private let table = NSTableView()
    private let addButton = NSButton(title: "Add", target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var rows: [Row] = []
    private var timer: Timer?
    private let existing: Set<String>
    private let classic: [(name: String, address: String)]
    private var completion: ((Device?) -> Void)?

    init(existing: [Device]) {
        self.existing = Set(existing.map(\.address))
        // Apple Watch can't connect over classic Bluetooth (trying makes macOS ask for a pairing code):
        // it is listed under Bluetooth LE instead.
        self.classic = Bluetooth.pairedDevices().filter {
            !$0.name.replacingOccurrences(of: "\u{00A0}", with: " ").localizedCaseInsensitiveContains("Apple Watch")
        }
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                        styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        build()
    }

    func begin(on window: NSWindow, completion: @escaping (Device?) -> Void) {
        self.completion = completion
        BLEScanner.shared.setDiscovering(true)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer!, forMode: .common)
        window.beginSheet(panel)
    }

    private func build() {
        let title = NSTextField(labelWithString: "Add a device")
        title.font = .boldSystemFont(ofSize: 14)
        hint.stringValue = "Hold your watch or phone right next to the Mac (unlocked, with Bluetooth on) - "
            + "it should move to the top of the list with the strongest signal. Apple devices show up after a few "
            + "seconds. Other devices must be paired in System Settings > Bluetooth first."
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = 512

        for (id, name, width) in [("name", "Device", 220.0), ("kind", "Type", 150.0), ("signal", "Signal", 120.0)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = name
            col.width = width
            table.addTableColumn(col)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.doubleAction = #selector(addClicked)
        table.target = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 240).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 512).isActive = true

        let other = NSButton(title: "Type an Address…", target: self, action: #selector(otherClicked))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancel.keyEquivalent = "\u{1b}"
        addButton.target = self
        addButton.action = #selector(addClicked)
        addButton.keyEquivalent = "\r"
        addButton.isEnabled = false
        let buttons = NSStackView(views: [other, NSView(), cancel, addButton])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [title, hint, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        buttons.widthAnchor.constraint(equalTo: scroll.widthAnchor).isActive = true
        panel.contentView = stack
        panel.setContentSize(stack.fittingSize)
    }

    private func refresh() {
        let selectedID = table.selectedRow >= 0 && table.selectedRow < rows.count ? rows[table.selectedRow].device.address : nil
        var list: [Row] = BLEScanner.shared.nearby()
            .filter { !existing.contains($0.id) }
            .map { Row(device: Device(name: $0.name, address: $0.id, kind: .le), signal: "\($0.signal) dBm") }
        list += classic.filter { !existing.contains($0.address) }
            .map { Row(device: Device(name: $0.name, address: $0.address, kind: .classic), signal: "paired") }
        rows = list
        table.reloadData()
        if let selectedID, let i = rows.firstIndex(where: { $0.device.address == selectedID }) {
            table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        }
        addButton.isEnabled = table.selectedRow >= 0
        if BLEScanner.shared.isDenied {
            hint.stringValue = "MacLocker isn't allowed to use Bluetooth. Turn it on in System Settings > "
                + "Privacy & Security > Bluetooth, then open this window again."
            hint.textColor = .systemOrange
        }
    }

    private func finish(_ device: Device?) {
        timer?.invalidate()
        timer = nil
        BLEScanner.shared.setDiscovering(false)
        panel.sheetParent?.endSheet(panel)
        let done = completion
        completion = nil
        done?(device)
    }

    @objc private func addClicked() {
        guard table.selectedRow >= 0, table.selectedRow < rows.count else { return }
        finish(rows[table.selectedRow].device)
    }

    @objc private func cancelClicked() { finish(nil) }

    /// A classic device by its MAC address (e.g. a phone that isn't nearby right now).
    @objc private func otherClicked() {
        let name = NSTextField()
        let address = NSTextField()
        name.placeholderString = "e.g. My phone"
        address.placeholderString = "e.g. A4:C3:F0:12:34:56"
        for f in [name, address] {
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: 240).isActive = true
        }
        let grid = NSGridView(views: [[NSTextField(labelWithString: "Name:"), name],
                                      [NSTextField(labelWithString: "Address:"), address]])
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.frame = NSRect(origin: .zero, size: grid.fittingSize)

        let a = NSAlert()
        a.messageText = "Classic Bluetooth device"
        a.informativeText = "For devices paired with this Mac in System Settings > Bluetooth (Android phones and "
            + "watches, headphones). Apple Watch and iPhone: pick them from the list instead."
        a.accessoryView = grid
        a.addButton(withTitle: "Add")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        guard let mac = Store.normalize(address.stringValue) else {
            let e = NSAlert()
            e.messageText = "That isn't a Bluetooth address"
            e.informativeText = "Use 12 hex digits, e.g. A4:C3:F0:12:34:56."
            e.runModal()
            return
        }
        let n = name.stringValue.trimmingCharacters(in: .whitespaces)
        finish(Device(name: n.isEmpty ? mac : n, address: mac, kind: .classic))
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        let r = rows[row]
        switch column?.identifier.rawValue {
        case "name": return NSTextField(labelWithString: r.device.name)
        case "kind": return NSTextField(labelWithString: r.device.kind == .le ? "Bluetooth LE" : "Classic (paired)")
        default: return NSTextField(labelWithString: r.signal)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        addButton.isEnabled = table.selectedRow >= 0
    }
}
