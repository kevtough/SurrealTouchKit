import CoreBluetooth
import Foundation

/// Finds Surreal Touch controllers (unofficial driver) over Bluetooth and keeps their state up to date.
/// Works on visionOS and macOS (pure CoreBluetooth). Delegate callbacks arrive on the main queue.
public final class SurrealManager: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    /// Called on the main queue whenever a controller's state changes.
    public var onUpdate: ((UUID, SurrealControllerState) -> Void)?

    public override init() { super.init() }

    /// Name fragments used to recognise the controllers. Adjust after running the logger.
    public static var nameHints = ["surreal", "svr"]

    public var decoder: SurrealDecoder = SurrealProtocolDecoder()
    /// Prints unknown packets (throttled) so you can see data flowing in the Xcode console.
    public var logRawPackets = false

    public private(set) var states: [UUID: SurrealControllerState] = [:]
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var lastLog: [String: Date] = [:]
    private let standardServices = [SurrealGATT.service, CBUUID(string: "180A"), CBUUID(string: "180F")]

    public func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            connectAlreadyPaired()
        }
    }

    public func stop() {
        central?.stopScan()
        for p in peripherals.values { central?.cancelPeripheralConnection(p) }
        peripherals.removeAll()
        states.removeAll()
    }

    /// Most recently updated controller, preferring the right hand.
    public var primary: SurrealControllerState? {
        let fresh = states.values.filter { $0.isFresh }
        return fresh.first { $0.hand == .right } ?? fresh.max { $0.lastUpdate < $1.lastUpdate }
    }

    public var all: [UUID: SurrealControllerState] { states }

    // MARK: - Discovery

    private func matches(_ name: String?) -> Bool {
        guard let name = name?.lowercased() else { return false }
        return Self.nameHints.contains { name.contains($0) }
    }

    /// Controllers paired in Settings → Bluetooth are already connected to the system.
    private func connectAlreadyPaired() {
        guard let central else { return }
        for p in central.retrieveConnectedPeripherals(withServices: [SurrealGATT.service]) { attach(p) }
        for p in central.retrieveConnectedPeripherals(withServices: standardServices) where matches(p.name) {
            attach(p)
        }
    }

    private func attach(_ p: CBPeripheral) {
        guard peripherals[p.identifier] == nil else { return }
        peripherals[p.identifier] = p
        var state = SurrealControllerState()
        state.name = p.name ?? "Surreal"
        let lower = state.name.lowercased()
        // Controllers advertise as e.g. "Surreal Touch L 4B9E" / "Surreal Touch R 8686".
        let words = lower.split(separator: " ")
        if lower.contains("left") || words.contains("l") { state.hand = .left }
        if lower.contains("right") || words.contains("r") { state.hand = .right }
        states[p.identifier] = state
        p.delegate = self
        central?.connect(p)
        print("[Surreal] connecting \(state.name)")
    }

    public func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn else {
            print("[Surreal] Bluetooth state \(c.state.rawValue)")
            return
        }
        connectAlreadyPaired()
        c.scanForPeripherals(withServices: nil, options: nil)
    }

    public func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        let name = p.name ?? (ad[CBAdvertisementDataLocalNameKey] as? String)
        let services = ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        if matches(name) || services.contains(SurrealGATT.service) { attach(p) }
    }

    public func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        print("[Surreal] connected \(p.name ?? "?")")
        p.discoverServices(nil)
    }

    public func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        print("[Surreal] failed \(p.name ?? "?"): \(error?.localizedDescription ?? "")")
        peripherals.removeValue(forKey: p.identifier)
        states.removeValue(forKey: p.identifier)
    }

    public func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        print("[Surreal] disconnected \(p.name ?? "?") — will reconnect when it wakes")
        // Controllers sleep when idle. Keep a pending connection so they come back on their own.
        if peripherals[p.identifier] != nil { c.connect(p) }
    }

    // MARK: - Data

    public func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] { p.discoverCharacteristics(nil, for: s) }
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            print("[Surreal] char \(ch.uuid.uuidString) service \(s.uuid.uuidString)")
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                p.setNotifyValue(true, for: ch)
            }
            if ch.properties.contains(.read) { p.readValue(for: ch) }
        }
    }

    public func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let data = ch.value, var state = states[p.identifier] else { return }
        // Surreal's SDK writes every echo packet straight back (latency / sync). Do the same so streaming behaves.
        if ch.uuid == SurrealGATT.sixDofEcho {
            p.writeValue(data, for: ch, type: .withoutResponse)
            return
        }
        if decoder.decode(characteristic: ch.uuid, data: data, into: &state) {
            state.lastUpdate = Date()
            states[p.identifier] = state
            onUpdate?(p.identifier, state)
        } else if logRawPackets {
            let key = "\(p.identifier)/\(ch.uuid)"
            if Date().timeIntervalSince(lastLog[key] ?? .distantPast) > 1 {
                lastLog[key] = Date()
                print("[Surreal] \(state.name) \(ch.uuid.uuidString) (\(data.count)b): \(data.hex)")
            }
        }
    }
}
