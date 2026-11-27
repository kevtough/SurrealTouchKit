#if os(macOS)
import AppKit
import SwiftUI
import SurrealTouchKit

/// Live view of what the app sees, plus targets to practise aiming and clicking on.
@MainActor
final class StatusModel: ObservableObject {
    struct Row: Identifiable {
        let id: String
        let hand: String
        let connected: Bool
        let pose: Bool
        let trigger: Float
        let grip: Float
        let stick: SIMD2<Float>
        let buttons: [String]
        let battery: Int?
    }

    @Published var rows: [Row] = []
    @Published var trusted = InputSynth.isTrusted
    @Published var enabled = true
    @Published var hits = 0
    @Published var target = CGPoint(x: 0.5, y: 0.5)

    private let engine: PointerEngine
    private var timer: Timer?

    init(engine: PointerEngine) {
        self.engine = engine
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        trusted = InputSynth.isTrusted
        enabled = engine.settings.enabled
        rows = engine.controllers.map { c in
            var b: [String] = []
            if c.primaryButton { b.append(engine.hand(of: c) == .left ? "X" : "A") }
            if c.secondaryButton { b.append(engine.hand(of: c) == .left ? "Y" : "B") }
            if c.thumbstickClick { b.append("Stick") }
            return Row(id: c.name, hand: "\(engine.hand(of: c))".capitalized, connected: c.isFresh,
                       pose: c.orientation != nil, trigger: c.trigger, grip: c.grip,
                       stick: c.thumbstick, buttons: b, battery: c.battery)
        }
    }

    func recentre() { engine.recentre() }
    func grant() {
        InputSynth.requestTrust()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func hit() {
        hits += 1
        target = CGPoint(x: .random(in: 0.1...0.9), y: .random(in: 0.15...0.85))
    }
}

struct StatusView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !model.trusted {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Accessibility is off, so the controller can't move the cursor yet.")
                    Spacer()
                    Button("Open Settings") { model.grant() }
                }
                .padding(10)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            if model.rows.isEmpty {
                Text("No controllers yet. Hold A+B / X+Y until the LED blinks green.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.rows) { r in
                HStack(spacing: 12) {
                    Circle().fill(r.connected ? .green : .gray).frame(width: 10, height: 10)
                    Text(r.hand).bold().frame(width: 50, alignment: .leading)
                    Text(r.pose ? "tracking" : "no pose").foregroundStyle(r.pose ? .primary : .secondary)
                        .frame(width: 70, alignment: .leading)
                    meter("Trigger", r.trigger)
                    meter("Grip", r.grip)
                    Text(String(format: "Stick %+.1f %+.1f", r.stick.x, r.stick.y)).monospacedDigit()
                    Text(r.buttons.joined(separator: " ")).bold().frame(width: 70, alignment: .leading)
                    Spacer()
                    if let b = r.battery { Text("\(b)%").foregroundStyle(.secondary) }
                }
                .font(.callout)
            }

            HStack {
                Text("Point the right controller, pull the trigger on the target. Hits: \(model.hits)")
                Spacer()
                Button("Recentre (or click the stick)") { model.recentre() }
            }
            .font(.callout)

            GeometryReader { g in
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5))
                    Button { model.hit() } label: {
                        ZStack {
                            Circle().fill(.red).frame(width: 70, height: 70)
                            Circle().fill(.white).frame(width: 44, height: 44)
                            Circle().fill(.red).frame(width: 20, height: 20)
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: model.target.x * g.size.width, y: model.target.y * g.size.height)
                }
            }
            .frame(minHeight: 320)
        }
        .padding(18)
        .frame(minWidth: 760, minHeight: 480)
    }

    private func meter(_ label: String, _ v: Float) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            ProgressView(value: Double(v)).frame(width: 60)
        }
    }
}

@MainActor
final class StatusWindowController {
    private var window: NSWindow?
    private let model: StatusModel

    init(engine: PointerEngine) { model = StatusModel(engine: engine) }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "SurrealPointer"
            w.contentView = NSHostingView(rootView: StatusView(model: model))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
#endif
