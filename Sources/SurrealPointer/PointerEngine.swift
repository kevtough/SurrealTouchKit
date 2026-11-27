#if os(macOS)
import AppKit
import simd
import SurrealTouchKit

/// Turns controller state into cursor movement, clicks and WASD.
/// Aim is absolute: the orientation at the last recentre points at the middle of the screen.
final class PointerEngine {
    let manager = SurrealManager()
    let synth = InputSynth()
    var settings: PointerSettings {
        didSet {
            if settings.mapping != oldValue.mapping {
                manager.decoder = SurrealProtocolDecoder(mapping: settings.mapping)
                recentre()
            }
            if !settings.enabled { synth.releaseAll() }
            settings.save()
        }
    }

    private var reference: simd_quatf?
    private var smoothed: CGPoint?
    private var lastStickClick = false
    private var timer: Timer?
    private var lastDebug = Date.distantPast
    private lazy var debugFile: FileHandle? = {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/surreal_pointer_debug.txt")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    /// Writes aim data to ~/Documents/surreal_pointer_debug.txt (10 lines a second) while aiming is being tuned.
    private func debugLog(_ line: String, force: Bool = false) {
        // Off unless turned on with: defaults write io.github.surrealtouchkit.SurrealPointer debugLog -bool YES
        guard UserDefaults.standard.bool(forKey: "debugLog") else { return }
        guard force || Date().timeIntervalSince(lastDebug) > 0.1 else { return }
        lastDebug = Date()
        let stamp = String(format: "%.1f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 10000))
        debugFile?.write((stamp + line + "\n").data(using: .utf8)!)
    }

    init(settings: PointerSettings) {
        self.settings = settings
        manager.decoder = SurrealProtocolDecoder(mapping: settings.mapping)
    }

    func start() {
        manager.start()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Next pose becomes "pointing at the centre of the screen".
    func recentre() {
        debugLog("RECENTRE", force: true)
        lastDebug = .distantPast
        reference = nil
        smoothed = nil
    }

    // MARK: - Controllers

    func hand(of s: SurrealControllerState) -> SurrealControllerState.Hand {
        // The advertised name ("Surreal Touch L 4B9E") is the most reliable source.
        let words = s.name.lowercased().split(separator: " ")
        if words.contains("l") { return .left }
        if words.contains("r") { return .right }
        guard let t = s.handType else { return s.hand }
        switch t {
        case 0: return settings.mapping.handZeroIsLeft ? .left : .right
        case 1: return settings.mapping.handZeroIsLeft ? .right : .left
        default: return .unknown
        }
    }

    var controllers: [SurrealControllerState] {
        manager.all.values.sorted { $0.name < $1.name }
    }

    /// Aims and clicks: right hand if known, otherwise the most recently updated controller with a pose.
    private func pointerController(_ fresh: [(UUID, SurrealControllerState)]) -> (UUID, SurrealControllerState)? {
        fresh.first { hand(of: $0.1) == .right && $0.1.orientation != nil }
            ?? fresh.filter { $0.1.orientation != nil }.max { $0.1.lastUpdate < $1.1.lastUpdate }
            ?? fresh.max { $0.1.lastUpdate < $1.1.lastUpdate }
    }

    // MARK: - Loop

    private func tick() {
        let fresh = manager.all.filter { $0.value.isFresh }.map { ($0.key, $0.value) }
        guard settings.enabled, InputSynth.isTrusted, let (aimID, aim) = pointerController(fresh) else {
            synth.releaseAll()
            return
        }

        // Stick click recentres.
        if aim.thumbstickClick && !lastStickClick { recentre() }
        lastStickClick = aim.thumbstickClick

        if let q = aim.orientation { moveCursor(q) }

        // Trigger = left click, grip = right click, with hysteresis.
        if synth.leftDown { if aim.trigger < settings.triggerUp { synth.setLeft(false) } }
        else if aim.trigger > settings.triggerDown { synth.setLeft(true) }
        if settings.gripRightClick {
            if synth.rightDown { if aim.grip < settings.triggerUp { synth.setRight(false) } }
            else if aim.grip > settings.triggerDown { synth.setRight(true) }
        } else {
            synth.setRight(false)
        }

        // WASD from the left hand if there is one, otherwise from the aiming controller.
        let move = fresh.first { hand(of: $0.1) == .left && $0.0 != aimID }?.1 ?? aim
        let t = settings.stickThreshold
        let x = move.thumbstick.x, y = move.thumbstick.y
        let on = settings.wasdEnabled
        synth.setKey(13, down: on && y > t)    // W
        synth.setKey(1, down: on && y < -t)    // S
        synth.setKey(0, down: on && x < -t)    // A
        synth.setKey(2, down: on && x > t)     // D
    }

    /// Heading and elevation of the controller's nose in the tracking world (+Y up), radians.
    private func heading(_ q: simd_quatf) -> (yaw: Float, pitch: Float) {
        let fw = q.act(settings.mapping.forwardAxis.vector)
        // The tracking world is left-handed (Unity-style, +Y up): facing -Z, the right-hand side is -X.
        return (atan2(-fw.x, -fw.z), asin(min(max(fw.y, -1), 1)))
    }

    private func moveCursor(_ q: simd_quatf) {
        // Aim from world heading/elevation, so twisting the wrist doesn't move the cursor.
        let now = heading(q)
        guard let ref = reference else {
            reference = q
            return
        }
        let zero = heading(ref)
        var yaw = now.yaw - zero.yaw
        if yaw > .pi { yaw -= 2 * .pi } else if yaw < -.pi { yaw += 2 * .pi }
        if settings.invertX { yaw = -yaw }
        let pitch = now.pitch - zero.pitch

        let screen = CGDisplayBounds(CGMainDisplayID())
        let range = max(settings.rangeDegrees, 5) * .pi / 180
        let pixelsPerRadian = Float(screen.width / 2) / range
        let dy = (settings.invertY ? -pitch : pitch) * pixelsPerRadian
        var target = CGPoint(x: screen.midX + CGFloat(yaw * pixelsPerRadian),
                             y: screen.midY - CGFloat(dy))
        target.x = min(max(target.x, screen.minX), screen.maxX - 1)
        target.y = min(max(target.y, screen.minY), screen.maxY - 1)

        let s = CGFloat(min(max(settings.smoothing, 0), 0.95))
        let p = smoothed.map { CGPoint(x: $0.x * s + target.x * (1 - s), y: $0.y * s + target.y * (1 - s)) } ?? target
        if let old = smoothed, abs(old.x - p.x) < 0.25, abs(old.y - p.y) < 0.25 { return }
        smoothed = p
        synth.move(to: p)
        debugLog(String(format: "yaw %+.1f° pitch %+.1f° -> x %.0f y %.0f  q %.3f %.3f %.3f %.3f",
                        yaw * 180 / .pi, pitch * 180 / .pi, p.x, p.y, q.imag.x, q.imag.y, q.imag.z, q.real))
    }
}
#endif
