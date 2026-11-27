# Surreal Touch Bluetooth protocol (unofficial)

Derived from Surreal's Apache-2.0 SDK ([github.com/surreal-interactive/SDK](https://github.com/surreal-interactive/SDK)).
No code from that SDK is included here; only the UUIDs and packet layouts below.

**Not yet tested on hardware.** Every entry below comes from reading the SDK library. Nothing is
marked certain until a `surreal-sniff` log confirms it.

Confidence: **Read from the library** = taken directly from the SDK library; **Likely** = derived from parsing code; **Unverified** = needs hardware.

## GATT layout — Read from the library

| Role | UUID | Properties |
|---|---|---|
| Main service | `6E401001-B5A3-F393-E0A9-E50E24DCCA9E` | — |
| Six-DoF pose | `6E401002-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Buttons | `6E401003-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Control (TLV commands, haptics) | `6E401004-B5A3-F393-E0A9-E50E24DCCA9E` | write |
| Gesture transform | `6E401005-B5A3-F393-E0A9-E50E24DCCA9E` | — |
| Control response | `6E401006-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Six-DoF echo | `6E400004-B5A3-F393-E0A9-E50E24DCCA9E` | notify + write |
| Device Information | `180A` (2A25 serial, 2A26 firmware, 2A27 hardware, 2A28 software, 2A50 PnP ID) | read |
| Battery | `180F` / `2A19` | read/notify |

The SDK subscribes to six-DoF, buttons, echo and control-response. No start command was found; enabling notifications appears to be enough.

**Echo:** every packet received on `6E400004` is written straight back to the same characteristic (write without response). Likely a latency/sync measurement — the driver does the same.

**Hand:** PnP ID (`2A50`) byte 3. **Confirmed on hardware:** 0 = left, 1 = right. The advertised name also carries it (`Surreal Touch L xxxx` / `Surreal Touch R xxxx`).

**Connecting (confirmed on hardware, macOS):** a new host's connection request is ignored until the controller is in pairing mode (hold A+B or X+Y for 3 s, LED blinks green). The Device Information service does not list 1812/HID characteristics to apps; advertising includes 1812, 180F, 180A and the main service.

## Buttons packet (`…1003`) — Likely

| Bytes | Type | Meaning |
|---|---|---|
| 0–7 | int64 LE | timestamp (must be non-zero) |
| 8 | uint8 | button bits 0–3 (*bit → button mapping Unverified*) |
| 9 | uint8 | trigger 0–255 |
| 10 | uint8 | grip 0–255 |
| 11 | uint8 | thumbstick X |
| 12 | uint8 | thumbstick Y |

Stick centre value is Unverified; the driver takes the first reading as rest.

## Pose packet (`…1002`) — Likely

| Bytes | Type | Meaning |
|---|---|---|
| 0–7 | int64 LE | timestamp |
| 8–35 | 7 × float32 | rotation quaternion + position (metres) |
| 36–39 | float32 | scalar passed alongside the pose (likely confidence) |
| 40–75 | 9 × float32 | three 3-vectors (likely velocity, angular velocity, acceleration) |

The SDK converts these to a rigid transform plus three 3-vectors. **Confirmed on hardware:** floats 0–2 are position and floats 3–6 the unit quaternion. *Component order is still Unverified*; the driver assumes x, y, z, w.

Pose is in the controller's own SLAM frame (the controllers track themselves with onboard cameras), not the headset's.

## Not yet decoded

- TLV command format on `…1004` (haptics, time sync)
- JSON messages (button calibration, VIO state queries)
- Gesture transform characteristic
