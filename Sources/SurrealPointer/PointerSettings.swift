#if os(macOS)
import Foundation
import SurrealTouchKit

/// Everything the menu lets you change, saved in UserDefaults.
struct PointerSettings: Codable, Equatable {
    var enabled = true
    var mapping = SurrealMapping()
    /// Degrees of controller turn from centre to the screen edge.
    var rangeDegrees: Float = 45
    /// 0 = raw, closer to 1 = smoother but laggier.
    var smoothing: Float = 0.5
    var invertX = false
    var invertY = false
    /// Trigger press/release thresholds (0–1), with hysteresis.
    var triggerDown: Float = 0.6
    var triggerUp: Float = 0.4
    var gripRightClick = true
    /// Stick deflection that counts as a WASD key press.
    var stickThreshold: Float = 0.5
    var wasdEnabled = true

    private static let key = "SurrealPointerSettings.v2"

    static func load() -> PointerSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(PointerSettings.self, from: data) else { return PointerSettings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
#endif
