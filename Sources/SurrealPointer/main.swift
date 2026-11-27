// SurrealPointer — macOS menu-bar app: point a Surreal Touch controller to move the cursor,
// trigger to click, grip to right-click, stick for WASD, stick click to recentre.
// Build the .app with scripts/build-pointer-app.sh (it needs Bluetooth and Accessibility permission).

#if os(macOS)
import AppKit
import SurrealTouchKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = PointerEngine(settings: .load())
    private var statusItem: NSStatusItem!
    private var statusLines: [NSMenuItem] = []
    private var refresh: Timer?
    private lazy var window = StatusWindowController(engine: engine)

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateIcon()
        rebuildMenu()
        if !InputSynth.isTrusted { InputSynth.requestTrust() }
        engine.start()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.updateStatus() }
        RunLoop.main.add(t, forMode: .common)
        refresh = t
        window.show()
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.show()
        return true
    }

    func applicationWillTerminate(_ note: Notification) { engine.synth.releaseAll() }

    // MARK: - Menu

    /// The same menu goes in the menu-bar icon and in the app's own "Controller" menu,
    /// because a crowded menu bar on a notched MacBook can hide the icon.
    private func rebuildMenu() {
        handlers.removeAll()
        statusLines = []
        statusItem.menu = makeMenu()

        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit SurrealPointer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let controllerItem = NSMenuItem()
        let controllerMenu = makeMenu()
        controllerMenu.title = "Controller"
        controllerItem.submenu = controllerMenu
        main.addItem(controllerItem)
        NSApp.mainMenu = main
        updateStatus()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(action("Show Window", key: "1") { [weak self] in self?.window.show() })
        menu.addItem(toggle("Enabled", engine.settings.enabled, key: "e") { $0.enabled.toggle() })
        menu.addItem(action("Recentre aim (or click the stick)", key: "r") { [weak self] in self?.engine.recentre() })
        menu.addItem(.separator())

        let lines = (0..<3).map { _ in
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        }
        lines.forEach(menu.addItem)
        statusLines += lines
        menu.addItem(.separator())

        let s = engine.settings
        menu.addItem(choice("Aim range (bigger = slower)", [20, 30, 45, 60, 90].map { ("±\(Int($0))°", Float($0)) }, s.rangeDegrees) { $0.rangeDegrees = $1 })
        menu.addItem(choice("Smoothing", [("Off", 0), ("Low", 0.3), ("Medium", 0.5), ("High", 0.75)], s.smoothing) { $0.smoothing = $1 })
        menu.addItem(toggle("Invert horizontal", s.invertX) { $0.invertX.toggle() })
        menu.addItem(toggle("Invert vertical", s.invertY) { $0.invertY.toggle() })
        menu.addItem(toggle("Grip = right click", s.gripRightClick) { $0.gripRightClick.toggle() })
        menu.addItem(toggle("Stick = WASD", s.wasdEnabled) { $0.wasdEnabled.toggle() })
        menu.addItem(.separator())
        menu.addItem(mappingMenu())
        menu.addItem(.separator())

        if !InputSynth.isTrusted {
            menu.addItem(action("Grant Accessibility permission…") {
                InputSynth.requestTrust()
                InputSynth.openAccessibilitySettings()
            })
        }
        menu.addItem(NSMenuItem(title: "Quit SurrealPointer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    /// The unverified protocol details, adjustable until a hardware log settles them.
    private func mappingMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Protocol mapping (unverified)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let m = engine.settings.mapping
        sub.addItem(choice("Hand byte", [("0 = Left", true), ("0 = Right", false)], m.handZeroIsLeft) { $0.mapping.handZeroIsLeft = $1 })
        sub.addItem(choice("Quaternion order", [("x, y, z, w", SurrealMapping.QuaternionOrder.xyzw), ("w, x, y, z", .wxyz)], m.quaternionOrder) { $0.mapping.quaternionOrder = $1 })
        let axes = SurrealMapping.Axis.allCases.map { ($0.rawValue, $0) }
        sub.addItem(choice("Forward axis", axes, m.forwardAxis) { $0.mapping.forwardAxis = $1 })
        sub.addItem(choice("Up axis", axes, m.upAxis) { $0.mapping.upAxis = $1 })
        sub.addItem(choice("Stick forward is", [("Raw Y towards 0", true), ("Raw Y towards 255", false)], m.stickYZeroIsUp) { $0.mapping.stickYZeroIsUp = $1 })
        sub.addItem(.separator())
        let bits = [("None", -1)] + (0...7).map { ("Bit \($0)", $0) }
        sub.addItem(choice("Primary (A/X) button", bits, m.primaryBit) { $0.mapping.primaryBit = $1 })
        sub.addItem(choice("Secondary (B/Y) button", bits, m.secondaryBit) { $0.mapping.secondaryBit = $1 })
        sub.addItem(choice("Stick click", bits, m.thumbstickBit) { $0.mapping.thumbstickBit = $1 })
        sub.addItem(choice("Menu button", bits, m.menuBit) { $0.mapping.menuBit = $1 })
        sub.addItem(.separator())
        sub.addItem(action("Reset to defaults") { [weak self] in self?.change { $0.mapping = SurrealMapping() } })
        item.submenu = sub
        return item
    }

    func menuWillOpen(_ menu: NSMenu) { updateStatus() }

    private func updateStatus() {
        guard !statusLines.isEmpty else { return }
        let cs = engine.controllers
        let trusted = InputSynth.isTrusted
        var lines: [String] = []
        if !trusted { lines.append("⚠︎ Needs Accessibility permission") }
        if cs.isEmpty { lines.append("No controllers — turn them on") }
        for c in cs.prefix(2) {
            let hand = engine.hand(of: c)
            let bits = String(String(c.buttonBits, radix: 2).reversed()).padding(toLength: 8, withPad: "0", startingAt: 0)
            let pose = c.orientation == nil ? "no pose" : "pose ok"
            let batt = c.battery.map { " · \($0)%" } ?? ""
            lines.append(String(format: "%@: bits %@ · trig %.2f · grip %.2f · %@%@",
                                "\(hand)".capitalized, bits, c.trigger, c.grip, pose, batt))
        }
        for (n, item) in statusLines.enumerated() {
            let i = n % 3
            item.title = i < lines.count ? lines[i] : ""
            item.isHidden = i >= lines.count
        }
        updateIcon()
    }

    private func updateIcon() {
        let active = engine.settings.enabled && engine.controllers.contains(where: \.isFresh)
        let name = active ? "dot.circle.and.hand.point.up.left.fill" : "gamecontroller"
        statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "SurrealPointer")
    }

    // MARK: - Menu helpers

    private var handlers: [ObjectIdentifier: () -> Void] = [:]

    private func change(_ f: (inout PointerSettings) -> Void) {
        var s = engine.settings
        f(&s)
        engine.settings = s
        rebuildMenu()
    }

    private func action(_ title: String, key: String = "", _ run: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: key)
        item.target = self
        handlers[ObjectIdentifier(item)] = run
        return item
    }

    private func toggle(_ title: String, _ on: Bool, key: String = "", _ f: @escaping (inout PointerSettings) -> Void) -> NSMenuItem {
        let item = action(title, key: key) { [weak self] in self?.change(f) }
        item.state = on ? .on : .off
        return item
    }

    private func choice<T: Equatable>(_ title: String, _ options: [(String, T)], _ current: T,
                                      _ set: @escaping (inout PointerSettings, T) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (label, value) in options {
            let o = action(label) { [weak self] in self?.change { set(&$0, value) } }
            o.state = value == current ? .on : .off
            sub.addItem(o)
        }
        item.submenu = sub
        return item
    }

    @objc private func fire(_ sender: NSMenuItem) { handlers[ObjectIdentifier(sender)]?() }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)   // Dock icon + app menu, so it can't get lost behind the notch
    app.run()
    _ = delegate
}
#else
print("SurrealPointer runs on macOS only.")
#endif
