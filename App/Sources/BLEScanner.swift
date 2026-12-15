import CoreBluetooth
import Foundation

/// Bluetooth LE: listens to the short broadcasts ("advertisements") that devices send all the time
/// and measures their signal. Nothing connects and nothing gets paired, so no prompts appear on the
/// Mac or on the device. Apple Watch, iPhone and iPad signed in to the same Apple Account as the Mac
/// keep the same identifier here even though their Bluetooth address changes every few minutes.
final class BLEScanner: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEScanner()

    struct Nearby {
        let id: String
        let name: String
        let signal: Int
    }

    private struct Seen {
        var peripheral: CBPeripheral
        var name: String?
        var model: String?
        var apple = false
        var samples: [(time: Date, rssi: Int)] = []
        var lastSeen = Date()
    }

    private let queue = DispatchQueue(label: "maclocker.ble")
    private var central: CBCentralManager!
    // Used on `queue` only.
    private var seen: [UUID: Seen] = [:]
    private var monitoring = false
    private var discovering = false
    private var identifying: CBPeripheral?
    private var identified: Set<UUID> = []

    /// A device not heard for this long counts as out of range.
    static let lostAfter: TimeInterval = 20

    private override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    /// Scanning for the monitored devices (while MacLocker is enabled, or the menu / Settings is open).
    func setMonitoring(_ on: Bool) {
        queue.async {
            self.monitoring = on
            self.updateScanning()
        }
    }

    /// Scanning for the "Add Device" list. Also looks up what unnamed Apple devices are.
    func setDiscovering(_ on: Bool) {
        queue.async {
            self.discovering = on
            if !on, let p = self.identifying {
                self.central.cancelPeripheralConnection(p)
                self.identifying = nil
            }
            self.updateScanning()
        }
    }

    var isPoweredOn: Bool { queue.sync { central.state == .poweredOn } }

    var isDenied: Bool { CBCentralManager.authorization == .denied || CBCentralManager.authorization == .restricted }

    /// The signal of a device: the median of the last 4 seconds, so single spikes don't count.
    func reading(_ id: String) -> Reading {
        queue.sync {
            guard let uuid = UUID(uuidString: id), let s = seen[uuid] else { return .outOfRange }
            let now = Date()
            guard now.timeIntervalSince(s.lastSeen) < Self.lostAfter, let last = s.samples.last else { return .outOfRange }
            let recent = s.samples.filter { now.timeIntervalSince($0.time) < 4 }.map(\.rssi)
            return .signal(median(recent.isEmpty ? [last.rssi] : recent))
        }
    }

    /// Devices heard in the last 10 seconds, strongest first.
    func nearby() -> [Nearby] {
        queue.sync {
            let now = Date()
            return seen.compactMap { id, s -> Nearby? in
                guard now.timeIntervalSince(s.lastSeen) < 10, !s.samples.isEmpty else { return nil }
                let recent = s.samples.filter { now.timeIntervalSince($0.time) < 5 }.map(\.rssi)
                let name = s.name ?? s.model.map(Self.friendly) ?? (s.apple ? "Apple device" : "Unknown device")
                return Nearby(id: id.uuidString, name: name, signal: median(recent.isEmpty ? [s.samples.last!.rssi] : recent))
            }
            .sorted { $0.signal > $1.signal }
        }
    }

    // MARK: Scanning

    private func updateScanning() {
        guard central.state == .poweredOn else { return }
        let want = monitoring || discovering
        if want && !central.isScanning {
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else if !want && central.isScanning {
            central.stopScan()
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        updateScanning()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        guard rssi < 0, rssi > -127 else { return }   // 127 = no value
        let now = Date()
        var s = seen[peripheral.identifier] ?? Seen(peripheral: peripheral)
        if let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name, !name.isEmpty {
            s.name = name
        }
        if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           data.count >= 2, data[data.startIndex] == 0x4C, data[data.startIndex + 1] == 0x00 {
            s.apple = true   // Apple's company ID
        }
        s.peripheral = peripheral
        s.samples.append((now, rssi))
        s.samples.removeAll { now.timeIntervalSince($0.time) > 15 }
        s.lastSeen = now
        seen[peripheral.identifier] = s

        if seen.count > 400 {
            seen = seen.filter { now.timeIntervalSince($0.value.lastSeen) < 60 }
        }
        if discovering { identifyNext() }
    }

    // MARK: What is this Apple device? (only for the "Add Device" list)
    // Apple devices don't broadcast their name. Reading the model ("Watch6,1", "iPhone15,2") from the
    // standard Device Information service needs a short connection, without pairing.

    private func identifyNext() {
        guard identifying == nil, central.state == .poweredOn else { return }
        let now = Date()
        guard let next = seen.values
            .filter({ $0.apple && $0.name == nil && $0.model == nil && !identified.contains($0.peripheral.identifier)
                      && now.timeIntervalSince($0.lastSeen) < 5 })
            .max(by: { ($0.samples.last?.rssi ?? -999) < ($1.samples.last?.rssi ?? -999) }) else { return }
        let p = next.peripheral
        identified.insert(p.identifier)
        identifying = p
        p.delegate = self
        central.connect(p, options: nil)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.identifying === p else { return }
            self.finishIdentifying(p)
        }
    }

    private func finishIdentifying(_ p: CBPeripheral) {
        central.cancelPeripheralConnection(p)
        if identifying === p { identifying = nil }
        if discovering { identifyNext() }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([CBUUID(string: "180A")])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishIdentifying(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: "180A") }) else {
            return finishIdentifying(peripheral)
        }
        peripheral.discoverCharacteristics([CBUUID(string: "2A24")], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let ch = service.characteristics?.first(where: { $0.uuid == CBUUID(string: "2A24") }) else {
            return finishIdentifying(peripheral)
        }
        peripheral.readValue(for: ch)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let data = characteristic.value, let model = String(data: data, encoding: .utf8), !model.isEmpty {
            seen[peripheral.identifier]?.model = model.trimmingCharacters(in: .controlCharacters)
        }
        finishIdentifying(peripheral)
    }

    /// "Watch6,1" -> "Apple Watch", "iPhone15,2" -> "iPhone".
    private static func friendly(_ model: String) -> String {
        for (prefix, name) in [("Watch", "Apple Watch"), ("iPhone", "iPhone"), ("iPad", "iPad"),
                               ("MacBookPro", "MacBook Pro"), ("MacBookAir", "MacBook Air"), ("Mac", "Mac"),
                               ("AppleTV", "Apple TV"), ("AudioAccessory", "HomePod")] where model.hasPrefix(prefix) {
            return name
        }
        return model
    }

    private func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
