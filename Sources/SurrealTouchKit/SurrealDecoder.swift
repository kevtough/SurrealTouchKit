import CoreBluetooth
import simd

/// Turns raw Bluetooth packets into controller state.
public protocol SurrealDecoder {
    /// Which local axis points "forward" out of the controller.
    var forwardAxis: SIMD3<Float> { get }
    /// Returns true if the packet changed the state.
    func decode(characteristic: CBUUID, data: Data, into state: inout SurrealControllerState) -> Bool
}

/// Surreal Touch GATT layout, derived from Surreal's Apache-2.0 SDK (github.com/surreal-interactive/SDK).
/// Not yet tested on hardware.
///
/// Confidence:
/// - UUIDs: read from the library.
/// - Buttons packet: high (byte offsets read from the parser).
/// - Pose packet: offsets high, quaternion component order is a best guess — verify with surreal-sniff.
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
    /// Unverified details (button bits, hand byte, quaternion order, forward axis).
    public var mapping: SurrealMapping

    public init(mapping: SurrealMapping = SurrealMapping()) { self.mapping = mapping }

    public var forwardAxis: SIMD3<Float> { mapping.forwardAxis.vector }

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
            let zero: SurrealControllerState.Hand = mapping.handZeroIsLeft ? .left : .right
            let one: SurrealControllerState.Hand = mapping.handZeroIsLeft ? .right : .left
            state.hand = hand == 0 ? zero : (hand == 1 ? one : .unknown)
            return true
        default:
            return false
        }
    }

    /// Bytes 0–7: int64 timestamp. Byte 8: button bits. Byte 9: trigger (0–127). Byte 10: grip (0–127). Bytes 11–12: stick X/Y (centre 128).
    private func decodeButtons(_ data: Data, into state: inout SurrealControllerState) -> Bool {
        guard let bits = data.u8(8), let trigger = data.u8(9), let grip = data.u8(10),
              let x = data.u8(11), let y = data.u8(12) else { return false }

        state.buttonBits = bits
        // Bit meaning not labelled in the SDK; set in `mapping` once the logger confirms it.
        state.primaryButton   = mapping.isPressed(mapping.primaryBit, in: bits)
        state.secondaryButton = mapping.isPressed(mapping.secondaryBit, in: bits)
        state.thumbstickClick = mapping.isPressed(mapping.thumbstickBit, in: bits)
        state.menu            = mapping.isPressed(mapping.menuBit, in: bits)
        // Hardware log: trigger and grip run 0–127; the stick rests at exactly 128 and spans 0–255.
        state.trigger = min(Float(trigger) / 127, 1)
        state.grip = min(Float(grip) / 127, 1)

        let raw = SIMD2(Float(x), Float(y))
        state.stickCentre = SIMD2(128, 128)
        var stick = (raw - SIMD2(128, 128)) / 127
        if mapping.stickYZeroIsUp { stick.y = -stick.y }   // +y = pushed forward
        stick = simd_clamp(stick, SIMD2(repeating: -1), SIMD2(repeating: 1))
        state.thumbstick = simd_length(stick) < 0.08 ? .zero : stick   // dead zone
        return true
    }

    /// Bytes 0–7: int64 timestamp. Bytes 8–19: position (m). Bytes 20–35: quaternion x, y, z, w.
    /// Bytes 36–39: confidence. Bytes 40–75: velocity (world, m/s), angular velocity (body, rad/s), acceleration.
    private func decodePose(_ data: Data, into state: inout SurrealControllerState) -> Bool {
        let f = (0..<7).compactMap { data.f32le(8 + $0 * 4) }
        guard f.count == 7 else { return false }

        let quatFirst = SIMD4(f[0], f[1], f[2], f[3])
        let quatLast  = SIMD4(f[3], f[4], f[5], f[6])
        func isUnit(_ q: SIMD4<Float>) -> Bool { abs(simd_length(q) - 1) < 0.05 }

        // Work out which block is the rotation by its length (a rotation quaternion has length 1).
        if isUnit(quatFirst) {
            state.orientation = quaternion(quatFirst)
            state.position = SIMD3(f[4], f[5], f[6])
        } else if isUnit(quatLast) {
            state.orientation = quaternion(quatLast)
            state.position = SIMD3(f[0], f[1], f[2])
        } else {
            return false
        }
        state.poseConfidence = data.f32le(36)
        return true
    }

    private func quaternion(_ v: SIMD4<Float>) -> simd_quatf {
        switch mapping.quaternionOrder {
        case .xyzw: simd_quatf(ix: v[0], iy: v[1], iz: v[2], r: v[3])
        case .wxyz: simd_quatf(ix: v[1], iy: v[2], iz: v[3], r: v[0])
        }
    }
}
