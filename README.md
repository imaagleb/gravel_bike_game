# 🚴 cycle_app

**A home-brew indoor-cycling trainer game.** Ride a real bike on a smart trainer
through a virtual forest road in **Godot** — and feel the trainer's resistance
follow the virtual gradient in real time. Steering and jumping come from a
**handlebar-mounted ESP32-S3 controller**: no gamepad, no VR rig, just your real
handlebars.

![Godot](https://img.shields.io/badge/Godot-4.x-478cbf?logo=godotengine&logoColor=white)
![ESP32-S3](https://img.shields.io/badge/ESP32--S3-PlatformIO-e7352c?logo=espressif&logoColor=white)
![Python](https://img.shields.io/badge/Python-bleak-3776ab?logo=python&logoColor=white)

---

## How it works

On Windows, enable Bluetooth, power up the T110 and close other trainer
apps. Choose **Подключить Magene T110** in the menu, pedal to check the
speed, then choose **Играть**. Keep `bridge.exe` beside the exported game.
The menu starts it automatically. Starting a ride without connecting
keeps the simulated speed model.

The game polls the bridge on localhost port 5005 for connection status
and FTMS Indoor Bike Data speed. After three seconds without a speed
sample the bike stops until telemetry resumes.

Three small programs pass data down a chain:

```
ESP32-S3 (input)  ──BLE HID──▶  Godot (game)  ──UDP :5005──▶  Python bridge (bleak)  ──BLE FTMS 0x11──▶  Magene T110 (trainer)
```

| Layer | Responsibility | Tech |
|-------|----------------|------|
| **Controller** | Reads handlebar tilt + buttons, advertises itself as a Bluetooth gamepad | ESP32-S3, MPU6050, PlatformIO |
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
Upload. Then pair **“Cycle Bike Controller”** in Windows Bluetooth settings.
Details → [`esp32_gamepad/README.md`](esp32_gamepad/README.md).

**2 · Start the bridge**

```powershell
cd bridge
pip install -r requirements.txt
python bridge.py --dry-run     # sanity-check without the trainer
python bridge.py               # real run (scans for "T110")
```

**3 · Play** — open `godot/project.godot` in Godot 4.x and press **F5**.

| Action | Gamepad | Keyboard |
|--------|---------|----------|
| Steer left / right | Handlebar tilt | `A` / `D` |
| Jump | BOOT button | `Space` |

## How it feels

- Long-wavelength **hills** create the gradient the trainer resists — climbs get
  heavy, descents spin easy.
- **Surface** alternates asphalt / gravel / grass; higher rolling resistance
  slows you down and is shown on the HUD.
- A simple **power model** drives the speed: `v = P / (m · g · (grade + Crr))`.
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
