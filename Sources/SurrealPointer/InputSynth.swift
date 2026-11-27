#if os(macOS)
import AppKit
import CoreGraphics

/// Posts synthetic mouse and keyboard events. Needs Accessibility permission.
final class InputSynth {
    private let source = CGEventSource(stateID: .hidSystemState)
    private(set) var leftDown = false
    private(set) var rightDown = false
    private var heldKeys = Set<CGKeyCode>()
    private var lastClick = (time: Date.distantPast, point: CGPoint.zero, count: 0)

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    /// Opens Privacy & Security → Accessibility and shows the app in Finder, so it can be added with "+" if it isn't listed.
    static func openAccessibilitySettings() {
        let urls = ["x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]
        if let url = urls.compactMap(URL.init(string:)).first { NSWorkspace.shared.open(url) }
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    func move(to p: CGPoint) {
        let type: CGEventType = leftDown ? .leftMouseDragged : (rightDown ? .rightMouseDragged : .mouseMoved)
        let button: CGMouseButton = rightDown && !leftDown ? .right : .left
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)?
            .post(tap: .cghidEventTap)
    }

    func setLeft(_ down: Bool) {
        guard down != leftDown else { return }
        leftDown = down
        let p = cursor
        var count = 1
        if down {
            let close = hypot(p.x - lastClick.point.x, p.y - lastClick.point.y) < 6
            if close, Date().timeIntervalSince(lastClick.time) < NSEvent.doubleClickInterval {
                count = lastClick.count + 1
            }
            lastClick = (Date(), p, count)
        } else {
            count = lastClick.count
        }
        post(down ? .leftMouseDown : .leftMouseUp, .left, at: p, clicks: count)
    }

    func setRight(_ down: Bool) {
        guard down != rightDown else { return }
        rightDown = down
        post(down ? .rightMouseDown : .rightMouseUp, .right, at: cursor, clicks: 1)
    }

    private func post(_ type: CGEventType, _ button: CGMouseButton, at p: CGPoint, clicks: Int) {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        e?.post(tap: .cghidEventTap)
    }

    func setKey(_ code: CGKeyCode, down: Bool) {
        guard heldKeys.contains(code) != down else { return }
        if down { heldKeys.insert(code) } else { heldKeys.remove(code) }
        CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap)
    }

    /// Lets go of every button and key this app is holding.
    func releaseAll() {
        setLeft(false)
        setRight(false)
        for k in heldKeys { setKey(k, down: false) }
    }
}
#endif
