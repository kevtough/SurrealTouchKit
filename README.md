# SurrealTouchKit

An open, unofficial Swift driver for **Surreal Touch** 6DoF controllers on visionOS, macOS and iOS.

Surreal's official SDK is Unity-only and ships its core as a closed library. SurrealTouchKit talks to the controllers directly over Bluetooth LE with plain CoreBluetooth, so native SwiftUI / RealityKit apps — and Macs — can use them.

> **Status: experimental.** The Bluetooth layout was derived from Surreal's Apache-2.0 SDK ([github.com/surreal-interactive/SDK](https://github.com/surreal-interactive/SDK)) and checked on hardware with `surreal-sniff` (buttons, hand, pose layout and axes). See [PROTOCOL.md](PROTOCOL.md) for what is confirmed and what still needs testing. Reports from controller owners are very welcome.

> Not affiliated with or endorsed by Surreal Interactive. "Surreal Touch" is their trademark, used here only to describe compatibility.

## What you get

- Trigger, grip, thumbstick and four buttons
- Controller rotation and position (in the controller's own tracking space)
- Left/right hand detection and battery level
- Works on Apple Vision Pro, Mac and iPhone/iPad
- `surreal-sniff`: a Mac command-line tool that logs and decodes everything the controllers send

## Install

In Xcode: **File → Add Package Dependencies…** and enter this repository's URL.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/kevtough-sudo/SurrealTouchKit.git", branch: "main")
```

Add `NSBluetoothAlwaysUsageDescription` to your app's Info.plist.

## Use

```swift
import SurrealTouchKit

let controllers = SurrealManager()
controllers.onUpdate = { id, state in
    if state.trigger > 0.6 { fire() }
    if let q = state.orientation { aim(with: q) }
}
controllers.start()
```

Or poll each frame: `controllers.primary` (prefers the right hand) or `controllers.all`.

### Aiming on Vision Pro

The controllers track themselves, so their rotation and position are in their own space, not the headset's. A simple approach that works well: take **position** from visionOS hand tracking and **direction** from the controller, then recentre the yaw when the player clicks the stick. The example game [Room Defence](#) does exactly this.

## Pairing

- **Vision Pro / iPhone:** pair in Settings → Bluetooth. `SurrealManager` finds already-paired controllers automatically.
- **Mac:** start your app or `surreal-sniff`, then put each controller in pairing mode (hold **A+B** or **X+Y** for 3 s until the LED blinks green). Outside pairing mode the controllers ignore connection requests from a new Mac.

## surreal-sniff (Mac)

```
swift run surreal-sniff auto
```

Lists controllers, connects, and prints decoded buttons and pose. Allow Terminal Bluetooth access when asked (System Settings → Privacy & Security → Bluetooth).

## SurrealPointer (Mac menu-bar app)

Use a controller as a mouse: point to move the cursor, trigger to click, grip to right-click,
stick for W/A/S/D, stick click (or ⌘R in the menu) to recentre.

```
scripts/build-pointer-app.sh && open build/SurrealPointer.app
```

It asks for Bluetooth and Accessibility permission (Accessibility is needed to send mouse and key events).
Set `SIGN_IDENTITY` to your codesigning identity so the Accessibility grant survives rebuilds.
The unverified protocol details (button bits, hand byte, quaternion order, forward/up axis) can be
changed from the menu under **Protocol mapping**, or in code with `SurrealProtocolDecoder(mapping:)`.

## Help verify the protocol

If you own a pair, run `surreal-sniff auto` and open an issue with:

1. The `bits=` value when pressing each button on its own
2. Which controller reports hand `0` and which `1`
3. A few `POSE` lines while holding still, and which of `|q1|` / `|q2|` reads ≈ 1.000

## License

MIT — see [LICENSE](LICENSE). This project contains no code or binaries from Surreal's SDK.
