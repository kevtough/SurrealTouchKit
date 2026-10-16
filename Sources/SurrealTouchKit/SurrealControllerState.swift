import Foundation
import simd

/// Live state of one Surreal Touch controller, filled in by a `SurrealDecoder`.
public struct SurrealControllerState {
    public init() {}

    public enum Hand: Sendable { case left, right, unknown }

    public var name = ""
    public var hand: Hand = .unknown
    public var trigger: Float = 0                 // 0...1
    public var grip: Float = 0                    // 0...1
    public var thumbstick: SIMD2<Float> = .zero   // -1...1
    public var primaryButton = false              // A / X
    public var secondaryButton = false            // B / Y
    public var thumbstickClick = false
    public var menu = false
    /// Orientation in the controller's own tracking frame (not the headset's).
    public var orientation: simd_quatf?
    /// Position in the controller's own SLAM frame, metres.
    public var position: SIMD3<Float>?
    public var battery: Int?
    public var poseConfidence: Float?
    /// Raw values, useful while confirming the protocol.
    public var buttonBits: UInt8 = 0
    public var handType: Int?
    /// Resting stick reading, taken from the first packet.
    public var stickCentre: SIMD2<Float>?
    public var lastUpdate: Date = .distantPast

    public var isFresh: Bool { Date().timeIntervalSince(lastUpdate) < 0.5 }
}

public extension Data {
    func u8(_ i: Int) -> UInt8? { i < count ? self[startIndex + i] : nil }

    func u16le(_ i: Int) -> UInt16? {
        guard i + 1 < count else { return nil }
        return UInt16(self[startIndex + i]) | UInt16(self[startIndex + i + 1]) << 8
    }

    func i16le(_ i: Int) -> Int16? { u16le(i).map { Int16(bitPattern: $0) } }

    func u32le(_ i: Int) -> UInt32? {
        guard i + 3 < count else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(self[startIndex + i + $1]) << (8 * UInt32($1)) }
    }

    func f32le(_ i: Int) -> Float? { u32le(i).map { Float(bitPattern: $0) } }

    var hex: String { map { String(format: "%02x", $0) }.joined(separator: " ") }
}
