# Surreal Touch Bluetooth protocol (unofficial)

Derived from Surreal's Apache-2.0 SDK ([github.com/surreal-interactive/SDK](https://github.com/surreal-interactive/SDK)).
No code from that SDK is included here; only the UUIDs and packet layouts below.

Entries marked **confirmed on hardware** were checked with `surreal-sniff` on a Surreal Touch ST1L/ST1R
pair (firmware 0.6.7) connected to a Mac. Everything else was read from the SDK library and is untested.

Confidence: **Confirmed on hardware** = seen in a sniff log; **Read from the library** = taken directly from the SDK library; **Likely** = derived from parsing code; **Unverified** = needs hardware.

## GATT layout — Read from the library

| Role | UUID | Properties |
|---|---|---|
| Main service | `6E401001-B5A3-F393-E0A9-E50E24DCCA9E` | — |
| Six-DoF pose | `6E401002-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Buttons | `6E401003-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Control (TLV commands, haptics) | `6E401004-B5A3-F393-E0A9-E50E24DCCA9E` | write |
| Gesture transform | `6E401005-B5A3-F393-E0A9-E50E24DCCA9E` | write (seen on hardware) |
| Control response | `6E401006-B5A3-F393-E0A9-E50E24DCCA9E` | notify |
| Six-DoF echo | `6E400004-B5A3-F393-E0A9-E50E24DCCA9E` | notify + write (not present on firmware 0.6.7) |
| Device Information | `180A` (2A25 serial, 2A26 firmware, 2A27 hardware, 2A28 software, 2A50 PnP ID) | read |
| Battery | `180F` / `2A19` | read/notify |

The SDK subscribes to six-DoF, buttons, echo and control-response. No start command was found; enabling notifications appears to be enough.

**Echo:** every packet received on `6E400004` is written straight back to the same characteristic (write without response). Likely a latency/sync measurement — the driver does the same.

**Hand:** PnP ID (`2A50`) byte 3. **Confirmed on hardware:** 0 = left, 1 = right. The advertised name also carries it (`Surreal Touch L xxxx` / `Surreal Touch R xxxx`).

**Connecting (confirmed on hardware, macOS):** a new host's connection request is ignored until the controller is in pairing mode (hold A+B or X+Y for 3 s, LED blinks green). The Device Information service does not list 1812/HID characteristics to apps; advertising includes 1812, 180F, 180A and the main service.

## Buttons packet (`…1003`) — confirmed on hardware

| Bytes | Type | Meaning |
|---|---|---|
| 0–7 | int64 LE | timestamp |
| 8 | uint8 | buttons: bit 0 = A/X, bit 1 = B/Y, bit 3 = stick click (*bit 3 Likely*). Menu was not seen. |
| 9 | uint8 | trigger 0–127 |
| 10 | uint8 | grip 0–127 |
| 11 | uint8 | thumbstick X, 0–255, rest 128 |
| 12 | uint8 | thumbstick Y, 0–255, rest 128 (*which end is forward: Likely 0, standard HID*) |

## Pose packet (`…1002`, 76 bytes) — confirmed on hardware

| Bytes | Type | Meaning |
|---|---|---|
| 0–7 | int64 LE | timestamp |
| 8–19 | 3 × float32 | position, metres |
| 20–35 | 4 × float32 | rotation quaternion, **x, y, z, w** |
| 36–39 | float32 | confidence (reads 1.0 while tracking) |
| 40–51 | 3 × float32 | velocity, world frame, m/s |
| 52–63 | 3 × float32 | angular velocity, controller frame, rad/s |
| 64–75 | 3 × float32 | acceleration (gravity removed) |

Frames: world **+Y is up**. In the controller's frame, **+Z points out of the nose** (forward) and **+Y out of the top**.
How this was settled: a point-at-screen → quarter twist → point-at-ceiling test. The rotation axes from the
quaternions (read as x, y, z, w) match the angular-velocity vector in bytes 52–63, and pointing up maps +Z to world +Y.

Pose is in the controller's own SLAM frame (the controllers track themselves with onboard cameras), not the headset's.
The control-response characteristic (`…1006`) also sends small JSON status messages, e.g. VIO state.

## Not yet decoded

- TLV command format on `…1004` (haptics, time sync)
- JSON messages on `…1006` beyond VIO state
- Gesture transform characteristic
