import CoreBluetooth
import simd

/// Turns raw Bluetooth packets into controller state.
public protocol SurrealDecoder {
    /// Which local axis points "forward" out of the controller.
    var forwardAxis: SIMD3<Float> { get }
    /// Returns true if the packet changed the state.
    func decode(characteristic: CBUUID, data: Data, into state: inout SurrealControllerState) -> Bool
}

/// Surreal Touch GATT layout, recovered from Surreal's own SDK library (HIDPeripheralDelegate / CoreBluetoothSystem).
///
/// Confidence:
/// - UUIDs: certain (read directly from the library).
/// - Buttons packet: high (byte offsets read from the parser).
/// - Pose packet: offsets high, quaternion component order is a best guess — verify with surreal_sniff.swift.
public enum SurrealGATT {
    public static let service        = CBUUID(string: "6E401001-B5A3-F393-E0A9-E50E24DCCA9E")
    public static let sixDof         = CBUUID(string: "6E401002-B5A3-F393-E0A9-E50E24DCCA9E") // notify: pose stream
    public static let buttons        = CBUUID(string: "6E401003-B5A3-F393-E0A9-E50E24DCCA9E") // notify: buttons/trigger/grip/stick
    public static let control        = CBUUID(string: "6E401004-B5A3-F393-E0A9-E50E24DCCA9E") // write: TLV commands (haptics etc.)
    public static let gesture        = CBUUID(string: "6E401005-B5A3-F393-E0A9-E50E24DCCA9E")
    public static let controlReply   = CBUUID(string: "6E401006-B5A3-F393-E0A9-E50E24DCCA9E") // notify: command responses
    public static let sixDofEcho     = CBUUID(string: "6E400004-B5A3-F393-E0A9-E50E24DCCA9E") // notify: SDK writes each packet straight back
    public static let pnpID          = CBUUID(string: "2A50") // byte 3 = hand type
    public static let batteryLevel   = CBUUID(string: "2A19")
}

public struct SurrealProtocolDecoder: SurrealDecoder {
    public init() {}

    public var forwardAxis: SIMD3<Float> { SIMD3(0, 0, -1) }   // Confirm once pose decodes.

    public func decode(characteristic: CBUUID, data: Data, into state: inout SurrealControllerState) -> Bool {
        switch characteristic {
        case SurrealGATT.buttons:      return decodeButtons(data, into: &state)
        case SurrealGATT.sixDof:       return decodePose(data, into: &state)
        case SurrealGATT.batteryLevel:
            guard let level = data.u8(0) else { return false }
            state.battery = Int(level)
            return true
        case SurrealGATT.pnpID:
            guard let hand = data.u8(3) else { return false }
            state.handType = Int(Int8(bitPattern: hand))
            state.hand = hand == 0 ? .left : (hand == 1 ? .right : .unknown)   // 0/1 mapping is a guess — swap if reversed.
            return true
        default:
            return false
        }
    }

    /// Bytes 0–7: int64 timestamp. Byte 8: button bits 0–3. Byte 9: trigger. Byte 10: grip. Bytes 11–12: stick X/Y.
    private func decodeButtons(_ data: Data, into state: inout SurrealControllerState) -> Bool {
        guard let bits = data.u8(8), let trigger = data.u8(9), let grip = data.u8(10),
              let x = data.u8(11), let y = data.u8(12) else { return false }

        state.buttonBits = bits
        // Bit meaning not labelled in the SDK; this order is a guess — check with the logger.
        state.primaryButton   = bits & 0x01 != 0
        state.secondaryButton = bits & 0x02 != 0
        state.thumbstickClick = bits & 0x04 != 0
        state.menu            = bits & 0x08 != 0
        state.trigger = Float(trigger) / 255
        state.grip = Float(grip) / 255

        // Stick centre unknown (128-centred or signed). Take the first reading as rest position.
        let raw = SIMD2(Float(x), Float(y))
        if state.stickCentre == nil { state.stickCentre = raw }
        let centre = state.stickCentre ?? SIMD2(128, 128)
        var stick = (raw - centre) / 127
        stick = simd_clamp(stick, SIMD2(repeating: -1), SIMD2(repeating: 1))
        state.thumbstick = simd_length(stick) < 0.08 ? .zero : stick   // dead zone
        return true
    }

    /// Bytes 0–7: int64 timestamp. Bytes 8–35: 7 floats (rotation + position). Byte 36: float.
    /// Bytes 40–75: three float vectors (likely velocity, angular velocity, acceleration).
    private func decodePose(_ data: Data, into state: inout SurrealControllerState) -> Bool {
        let f = (0..<7).compactMap { data.f32le(8 + $0 * 4) }
        guard f.count == 7 else { return false }

        let quatFirst = SIMD4(f[0], f[1], f[2], f[3])
        let quatLast  = SIMD4(f[3], f[4], f[5], f[6])
        func isUnit(_ q: SIMD4<Float>) -> Bool { abs(simd_length(q) - 1) < 0.05 }

        // Work out which block is the rotation by its length (a rotation quaternion has length 1).
        if isUnit(quatFirst) {
            state.orientation = simd_quatf(ix: f[0], iy: f[1], iz: f[2], r: f[3])
            state.position = SIMD3(f[4], f[5], f[6])
        } else if isUnit(quatLast) {
            state.orientation = simd_quatf(ix: f[3], iy: f[4], iz: f[5], r: f[6])
            state.position = SIMD3(f[0], f[1], f[2])
        } else {
            return false
        }
        state.poseConfidence = data.f32le(36)
        return true
    }
}
