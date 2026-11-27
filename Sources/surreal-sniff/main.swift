// surreal-sniff — log and decode what Surreal Touch controllers send (macOS).
// Usage:
//   swift run surreal-sniff              -> list nearby named devices
//   swift run surreal-sniff <name>       -> connect to devices whose name contains <name> and log all data
//   swift run surreal-sniff auto         -> connect to anything advertising the Surreal service
//                                           (or whose name contains "surreal" / "svr")
// Unpair the controllers from Vision Pro first. Allow Terminal Bluetooth access when macOS asks.

import Foundation
import CoreBluetooth
setvbuf(stdout, nil, _IOLBF, 0)

final class Sniffer: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var seen = Set<UUID>()
    private var lastValue: [String: Data] = [:]
    private var lastPrint: [String: Date] = [:]
    private let filter = CommandLine.arguments.dropFirst().first?.lowercased()
    private let start = Date()
    private var lastDecoded: [String: String] = [:]
    private var lastPoseLog: [UUID: Date] = [:]
    private let nameHints = ["surreal", "svr"]

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn else {
            print("Bluetooth not ready (state \(c.state.rawValue))")
            return
        }
        print(filter == nil ? "Listing devices… (Ctrl-C to stop)" : "Looking for '\(filter!)'…")
        c.scanForPeripherals(withServices: nil, options: nil)
        // Controllers already connected to this Mac don't advertise; pick them up directly.
        let known = [CBUUID(string: "6E401001-B5A3-F393-E0A9-E50E24DCCA9E"), CBUUID(string: "1812")]
        for p in c.retrieveConnectedPeripherals(withServices: known) {
            let lower = (p.name ?? "").lowercased()
            let wanted = filter == "auto" ? nameHints.contains { lower.contains($0) } : lower.contains(filter ?? "surreal")
            guard wanted else { continue }
            print("ALREADY CONNECTED \(p.name ?? "?")")
            if filter != nil, !seen.contains(p.identifier) {
                seen.insert(p.identifier); peripherals[p.identifier] = p; p.delegate = self; connect(p)
            }
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        let name = p.name ?? (ad[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        guard !seen.contains(p.identifier) else { return }
        let serviceList = ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let isSurreal = serviceList.contains(CBUUID(string: "6E401001-B5A3-F393-E0A9-E50E24DCCA9E"))
        guard !name.isEmpty || isSurreal else { return }
        seen.insert(p.identifier)
        let services = serviceList.map(\.uuidString).joined(separator: ",")
        let connectable = (ad[CBAdvertisementDataIsConnectable] as? NSNumber).map { $0.boolValue ? "yes" : "NO" } ?? "?"
        print("FOUND  \(name)\(isSurreal ? "  <-- SURREAL" : "")  rssi=\(rssi)  connectable=\(connectable)  services=\(services.isEmpty ? "-" : services)")

        let lower = name.lowercased()
        let autoMatch = isSurreal || nameHints.contains { lower.contains($0) }
        guard let filter, lower.contains(filter) || (filter == "auto" && autoMatch) else { return }
        peripherals[p.identifier] = p
        p.delegate = self
        print("CONNECT \(name)")
        connect(p)
    }

    /// Connects and leaves the request pending (CoreBluetooth never times out), reporting every 10 s.
    private func connect(_ p: CBPeripheral) {
        if p.state == .disconnected { central.connect(p) }
        waitReport(p, seconds: 10)
    }

    private func waitReport(_ p: CBPeripheral, seconds: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, p.state != .connected else { return }
            print("STILL CONNECTING \(p.name ?? "?") after \(seconds)s (state \(p.state.rawValue))")
            if p.state == .disconnected { self.central.connect(p) }
            if seconds < 300 { self.waitReport(p, seconds: seconds + 10) }
        }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        print("CONNECTED \(p.name ?? "?")")
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        print("FAILED \(p.name ?? "?"): \(error.map { "\($0)" } ?? "unknown")")
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        print("DISCONNECTED \(p.name ?? "?") \(error.map { "\($0)" } ?? "") — reconnecting when it wakes")
        if peripherals[p.identifier] != nil { connect(p) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] {
            print("SERVICE \(s.uuid.uuidString)")
            p.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            print("  CHAR \(ch.uuid.uuidString)  [\(describe(ch.properties))]  service=\(s.uuid.uuidString)")
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                p.setNotifyValue(true, for: ch)
            }
            if ch.properties.contains(.read) {
                p.readValue(for: ch)
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let data = ch.value else { return }
        let id = ch.uuid.uuidString.uppercased()
        // Surreal SDK echoes these straight back; do the same.
        if id == "6E400004-B5A3-F393-E0A9-E50E24DCCA9E" {
            p.writeValue(data, for: ch, type: .withoutResponse)
            return
        }
        if id == "6E401003-B5A3-F393-E0A9-E50E24DCCA9E", data.count >= 13 {
            let b = [UInt8](data)
            let bits = String(String(b[8], radix: 2).reversed()).padding(toLength: 8, withPad: "0", startingAt: 0)
            let line = "BUTTONS bits(0→7)=\(bits) raw=0x\(String(format: "%02x", b[8])) trigger=\(b[9]) grip=\(b[10]) x=\(b[11]) y=\(b[12])"
            let key = "\(p.identifier)/\(id)"
            if line != lastDecoded[key] { lastDecoded[key] = line; print("\(p.name ?? "?") \(line)") }
            return
        }
        if id == "2A50", data.count >= 4 {
            print("\(p.name ?? "?") HAND byte3=\(Int8(bitPattern: data[data.startIndex + 3]))  pnp=\(data.map { String(format: "%02x", $0) }.joined(separator: " "))")
            return
        }
        if id == "6E401002-B5A3-F393-E0A9-E50E24DCCA9E", data.count >= 36 {
            let f = (0..<min(17, (data.count - 8) / 4)).map { i -> Float in
                data.subdata(in: (8 + i * 4)..<(12 + i * 4)).withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            }
            let n1 = sqrt(f[0]*f[0] + f[1]*f[1] + f[2]*f[2] + f[3]*f[3])
            let n2 = sqrt(f[3]*f[3] + f[4]*f[4] + f[5]*f[5] + f[6]*f[6])
            let now = Date()
            if now.timeIntervalSince(lastPoseLog[p.identifier] ?? .distantPast) > 0.1 {
                lastPoseLog[p.identifier] = now
                let extra = f.dropFirst(7).map { String(format: "%.4f", $0) }.joined(separator: " ")
                print(String(format: "%8.3f %@ POSE %.4f %.4f %.4f %.4f %.4f %.4f %.4f  |q1|=%.3f |q2|=%.3f  extra %@",
                             now.timeIntervalSince(start), p.name ?? "?", f[0], f[1], f[2], f[3], f[4], f[5], f[6], n1, n2, extra))
            }
            return
        }
        let key = "\(p.identifier.uuidString.prefix(4))/\(ch.uuid.uuidString)"
        let now = Date()
        // Print on change, at most 10x per second per characteristic (pose data streams constantly).
        if lastValue[key] == data { return }
        if let t = lastPrint[key], now.timeIntervalSince(t) < 0.1, lastValue[key]?.count == data.count { return }
        lastValue[key] = data
        lastPrint[key] = now
        let hex = data.map { String(format: "%02x", $0) }.joined(separator: " ")
        print(String(format: "%8.3f ", now.timeIntervalSince(start)) + "\(p.name ?? "?") \(ch.uuid.uuidString) (\(data.count)b): \(hex)")
    }

    private func describe(_ p: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if p.contains(.read) { out.append("read") }
        if p.contains(.write) { out.append("write") }
        if p.contains(.writeWithoutResponse) { out.append("writeNR") }
        if p.contains(.notify) { out.append("notify") }
        if p.contains(.indicate) { out.append("indicate") }
        return out.joined(separator: ",")
    }
}

let sniffer = Sniffer()
RunLoop.main.run()
