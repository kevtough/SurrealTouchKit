import Foundation
import simd

/// Protocol details that differ between guesses, kept in one adjustable place.
/// Defaults match a hardware log (Surreal Touch ST1L/ST1R, firmware 0.6.7).
public struct SurrealMapping: Codable, Equatable, Sendable {
    public init() {}

    /// Bit index (0–7) in buttons byte 8 for each button. -1 disables a button.
    /// Hardware log: A/X = bit 0, B/Y = bit 1, stick click = bit 3. The menu button was never reported.
    public var primaryBit = 0
    public var secondaryBit = 1
    public var thumbstickBit = 3
    public var menuBit = -1

    /// True if a raw stick Y below centre (towards 0) means pushed forward/up, as in standard HID.
    public var stickYZeroIsUp = true

    /// PnP ID (2A50) byte 3: true if 0 means left (and 1 right).
    public var handZeroIsLeft = true

    public enum QuaternionOrder: String, Codable, CaseIterable, Sendable {
        case xyzw, wxyz
    }
    /// Component order of the four quaternion floats. Hardware log: x, y, z, w
    /// (matches the body-frame gyro in floats 11–13 of the pose packet).
    public var quaternionOrder: QuaternionOrder = .xyzw

    public enum Axis: String, Codable, CaseIterable, Sendable {
        case posX = "+X", negX = "-X", posY = "+Y", negY = "-Y", posZ = "+Z", negZ = "-Z"

        public var vector: SIMD3<Float> {
            switch self {
            case .posX: SIMD3(1, 0, 0)
            case .negX: SIMD3(-1, 0, 0)
            case .posY: SIMD3(0, 1, 0)
            case .negY: SIMD3(0, -1, 0)
            case .posZ: SIMD3(0, 0, 1)
            case .negZ: SIMD3(0, 0, -1)
            }
        }
    }
    /// Local controller axis that points out of the controller's nose. Hardware log: +Z.
    public var forwardAxis: Axis = .posZ
    /// Local controller axis that points up out of the top of the controller. Hardware log: +Y.
    public var upAxis: Axis = .posY

    func isPressed(_ bit: Int, in bits: UInt8) -> Bool {
        (0...7).contains(bit) && bits & (1 << UInt8(bit)) != 0
    }
}
