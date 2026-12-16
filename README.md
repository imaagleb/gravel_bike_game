# 🚴 cycle_app

**A home-brew indoor-cycling trainer game.** Ride a real bike on a smart trainer
through a virtual forest road in **Godot** — and feel the trainer's resistance
follow the virtual gradient in real time. Steer and jump with an Xbox controller,
a handlebar-mounted ESP32-S3 controller or your keyboard.

![Godot](https://img.shields.io/badge/Godot-4.x-478cbf?logo=godotengine&logoColor=white)
![ESP32-S3](https://img.shields.io/badge/ESP32--S3-PlatformIO-e7352c?logo=espressif&logoColor=white)
![Python](https://img.shields.io/badge/Python-bleak-3776ab?logo=python&logoColor=white)

---

## How it works

On Windows, enable Bluetooth, power up the T110 and close other trainer
apps. Choose **Подключить Magene T110** in the menu, pedal to check the
speed, then choose **Играть**. Keep `bridge.exe` beside the exported game.
The menu starts it automatically. Without a trainer the bike starts at rest.
Push the left stick up to accelerate, release to coast and pull down to brake.

With the T110, open the pause menu and adjust **Скорость от T110** using
the mouse or D-pad. The multiplier defaults to 1.5× and ranges from 1× to 3×.
It scales in-game speed only. Cadence and resistance commands stay unchanged.
The game saves the selection in `user://trainer.cfg`.

The game polls the bridge on localhost port 5005 for connection status
and FTMS Indoor Bike Data speed. After three seconds without a speed
sample the bike stops until telemetry resumes.

Three small programs pass data down a chain:

```
ESP32-S3 (input)  ──BLE HID──▶  Godot (game)  ──UDP :5005──▶  Python bridge (bleak)  ──BLE FTMS 0x11──▶  Magene T110 (trainer)
```

| Layer | Responsibility | Tech |
|-------|----------------|------|
| **Controller** | Reads handlebar yaw and BOOT over USB or BLE HID | ESP32-S3, MPU6050, PlatformIO |
| **Game** | Rides a 3D bike on a procedural road; computes gradient & surface; streams them over UDP | Godot 4.x (GDScript) |
| **Bridge** | Converts the UDP stream into FTMS `0x11` resistance commands for the trainer | Python, `bleak`, `asyncio` |

## Hardware

| Part | Model | Notes |
|------|-------|-------|
| Smart trainer | **Magene T110** | BLE FTMS only (no ANT+); simulated gradient capped at **±6 %** |
| Bike | Shulz *Boys Don't Cry* | touring / MTB / gravel |
| Controller | **ESP32-S3** + **MPU6050** | 6-axis IMU + button, flashed via PlatformIO |
| PC | Windows · Godot 4.x · Python 3.10+ | runs the game and the bridge |

## Repository layout

```
cycle_app/
├── esp32_gamepad/     # Step 1 — controller firmware (PlatformIO)
│   ├── platformio.ini
│   └── src/main.cpp
├── godot/             # Step 2 — the game
│   ├── project.godot
│   ├── scenes/main.tscn
│   └── scripts/{game,terrain,bike,hud}.gd
└── bridge/            # Steps 3–4 — UDP ↔ BLE bridge
    ├── bridge.py
    ├── test_protocol.py
    └── requirements.txt
```

Each folder has its own README with the details.

## Quick start

> You can try the **game + bridge with no hardware at all** first (keyboard +
> `--dry-run`), then add the ESP32 and the trainer.

**1 · Flash the controller** — open `esp32_gamepad/` in VS Code (PlatformIO) and
Upload. Power the board, enable Bluetooth and click **Подключить** under **Датчик угла руля** in the game.
Details → [`esp32_gamepad/README.md`](esp32_gamepad/README.md).

**2 · Start the bridge**

```powershell
cd bridge
pip install -r requirements.txt
python bridge.py --dry-run     # sanity-check without the trainer
python bridge.py               # real run (scans for "T110")
```

**3 · Play** — open `godot/project.godot` in Godot 4.x and press **F5**.

Select Keyboard, Gamepad or ESP32 in the main menu. The selection persists.
ESP32 uses the Bluetooth handlebar for steering and keyboard for other ride
controls. Hold the right mouse button to look around. The coastal route
guides the rider along the road and allows two metres of steering either side.

| Action | Xbox | ESP32 | Keyboard |
|--------|------|-------|----------|
| Steer left / right | Right stick | Horizontal turn (gyro Z) | `A` / `D` |
| Accelerate / brake without trainer | Left stick up / down | ↑ / ↓ | ↑ / ↓ |
| Lean forward / back | Left stick up / down (hold LB on the ground without a trainer) | `W` / `S` | `W` / `S` |
| Center steering | — | BOOT button | — |
| Jump | X | `Space` | `Space` |
| Cycle camera | Y | — | `C` |
| Rear, close, cockpit, side, overhead | — | — | `1` to `5` |
| Pause / resume | Menu | — | `Esc` |

Hold LB without a trainer and move the left stick up for the front wheel
or down for the rear. Track the moving green zone with the white dot.
On keyboard, tap W or S to adjust the dot. After losing balance, centre
the stick before trying again. Front-wheel balance disables pedal drive.

In the air, use the right stick horizontally (A/D) to turn and the left
stick vertically (W/S) to flip. Centre the throttle first if you took off
while accelerating. Release to slow rotation or countersteer to reverse.
Both axes work together. The bike lands facing the angle you chose.
Try the pink ramp 45 m ahead for extra airtime.

## Island and navigation

Choose **Маршруты · 16** from the main menu or **Карта и маршруты**
from pause. Preview a course by clicking its name or cycling with Q/E or
LB/RB. Press Enter, Xbox A or the start button to ride the highlighted loop.
The six easy rides include the original coast route and five gravel loops
with grades up to 2.7%. Five intermediate road circuits reach about 6.2%.
Five hard loops have longer climbs with peak grades from 8.2% to 12%.
The T110 bridge caps the grade sent to the trainer at 6%. All rides last
20–30 minutes. Elevation gain and distance on the start button are per lap.
The timer counts moving time, repeating the loop if needed.
Return to the map to leave the route early. The finish screen shows
the total in-game distance.

In free ride, enter a glowing start circle to begin the corresponding loop
at your current speed. The direction follows your approach. Click a start
on the map and choose **Ехать к старту** (F or R3) to mark it on the minimap.
While a destination is marked, other circles are inactive. Select the same
point again and choose **Убрать метку** to restore all starts.

The island measures 4 km through the start, about ten minutes at a steady
24 km/h on a straight crossing. A gravel trail circles the island just inland
from the beach. The sea marks the riding boundary.

The minimap follows the bike with north up. Open **Карта острова** in the
pause menu to see the whole island. Zoom in to see jump ramps. Drag the map
or move the left stick to pan. Use the mouse wheel or LB/RB to zoom, X to
find the bike, Y for the whole island, and B or Esc to return to pause.

## How it feels

- Long-wavelength **hills** create the gradient the trainer resists — climbs get
  heavy, descents spin easy.
- **Surface** alternates asphalt / gravel / grass; higher rolling resistance
  slows you down and is shown on the HUD.
- In manual mode, stick deflection sets the desired speed. Grade, rolling resistance and drag affect coasting.
- The HUD shows **speed, grade, surface and elevation** live.

## Testing

```powershell
cd bridge
python test_protocol.py       # → ALL OK  (packet formats, clamping, real UDP receive)
```

The firmware is verified to build cleanly for `esp32-s3-devkitc-1`
(RAM ≈ 11 %, Flash ≈ 25 %).

## Configuration & tuning

| Where | What you can change |
|-------|---------------------|
| `esp32_gamepad/src/main.cpp` | I2C/button pins, `MAX_TILT_DEG`, deadzone, filter, report rate |
| `godot/scripts/game.gd` | UDP host/port, send rate, rider power & mass, speed limits |
| `bridge/bridge.py` | trainer name, UDP port, grade clamp, rolling / wind resistance |

## Status

- [x] **Step 1** — ESP32-S3 as a BLE gamepad → `esp32_gamepad/`
- [x] **Step 2** — Godot game (gamepad input, 3D bike, gradient, surfaces) → `godot/`
- [x] **Step 3** — Python bridge (FTMS `0x11` to the T110) → `bridge/`
- [x] **Step 4** — Godot → UDP → trainer, end to end

**Next ideas:** read real power/cadence back from the trainer, nicer terrain art,
route selection, and a multiplayer ghost.

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Controller missing in Windows Bluetooth | Re-check the serial log for `[BLE] Advertising…`; the board reboots after pairing |
| `[MPU] Not found!` in the log | Wrong I2C pins — verify wiring against your S3 board (see Step 1 README) |
| Godot ignores the handlebar | Different axis/button indices — edit `_setup_input_map()` in `game.gd` |
| `Trainer not found` | Wake the T110 (pedal once), confirm Bluetooth is on, try `--scan-timeout 15` |
| Empty serial log | Mismatch between the USB-C and UART ports — see the Step 1 README |

## License

Personal project — use and adapt freely.
