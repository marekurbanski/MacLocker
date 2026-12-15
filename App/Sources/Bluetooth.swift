import Foundation
import IOBluetooth

/// What one check of a device found.
enum Reading: Equatable {
    case signal(Int)        // connected, signal strength in dBm (e.g. -58)
    case connectedNoSignal  // connected, but macOS doesn't report the strength right now
    case outOfRange         // can't connect: away, switched off or Bluetooth disabled on it

    var text: String {
        switch self {
        case .signal(let dBm): return "\(dBm) dBm"
        case .connectedNoSignal: return "connected"
        case .outOfRange: return "out of range"
        }
    }
}

/// Classic Bluetooth (the same pairing you see in System Settings > Bluetooth), for Android phones,
/// watches and headphones. Apple Watch and iPhone use Bluetooth LE instead (BLEScanner.swift).
/// The signal strength (RSSI) of a device is known only while it is connected,
/// so a device that isn't connected is connected first.
enum Bluetooth {
    static var isPoweredOn: Bool {
        guard let host = IOBluetoothHostController.default() else { return false }
        return host.powerState == kBluetoothHCIPowerStateON
    }

    /// Devices paired with this Mac: (name, address).
    static func pairedDevices() -> [(name: String, address: String)] {
        let list = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return list.compactMap { d in
            guard let raw = d.addressString, let address = Store.normalize(raw) else { return nil }
            return (d.nameOrAddress ?? d.name ?? raw, address)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The signal of a device that is already connected, without connecting (for the live preview).
    static func peek(_ address: String) -> Reading? {
        guard let device = IOBluetoothDevice(addressString: address), device.isConnected() else { return nil }
        let raw = Int(device.rawRSSI())
        return raw != 127 && raw != 0 ? .signal(raw) : .connectedNoSignal
    }

    /// Checks one device. Blocks for up to ~3 s while connecting - call it off the main thread.
    static func read(_ address: String) -> Reading {
        guard let device = IOBluetoothDevice(addressString: address) else { return .outOfRange }
        if !device.isConnected() {
            // Never start a new pairing (macOS would show a pairing-code prompt).
            guard device.isPaired() else { return .outOfRange }
            // Page timeout is counted in 0.625 ms slots: 4800 = 3 s.
            let result = device.openConnection(nil, withPageTimeout: 4800, authenticationRequired: false)
            guard result == kIOReturnSuccess, device.isConnected() else { return .outOfRange }
            usleep(300_000)   // the first RSSI value needs a moment after connecting
        }
        let raw = Int(device.rawRSSI())
        if raw != 127 && raw != 0 { return .signal(raw) }   // 127 = not available
        return .connectedNoSignal
    }
}
