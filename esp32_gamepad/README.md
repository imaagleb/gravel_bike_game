# ESP32-S3 BLE Bike Controller (Step 1)

Firmware that turns an **ESP32-S3 + MPU6050** into a **Bluetooth (BLE) gamepad**.
Handlebar **tilt (Roll)** drives the gamepad **X axis**; the **BOOT button** is the
**jump** button (gamepad button 1). The PC/Godot then sees a plain HID gamepad —
no drivers, no Python.

```
MPU6050 --(I2C)--> ESP32-S3 --(BLE HID)--> Windows --> Godot
```

## Wiring (default — confirm for your DevKit!)

| MPU6050 | ESP32-S3 | Notes                          |
|---------|----------|--------------------------------|
| VCC     | 3V3      | 3.3 V only                     |
| GND     | GND      | common ground                  |
| SDA     | GPIO 8   | change `PIN_I2C_SDA` if needed |
| SCL     | GPIO 9   | change `PIN_I2C_SCL` if needed |
| —       | GPIO 0   | BOOT button, active LOW (jump) |

> **Important:** `GPIO 8 / GPIO 9` are the default I2C pins on a plain
> `ESP32-S3-DevKitC-1`. Other S3 boards (DevKitM-1, custom PCBs, S3-Zero, …) may
> use different pins and/or have an external pull-up. Tell me your exact board
> model and I'll adjust `PIN_I2C_SDA` / `PIN_I2C_SCL` in `src/main.cpp`.

Any button between **GPIO 0** and **GND** works as "jump" (the on-board BOOT
button already does this).

## Build & flash (VS Code + PlatformIO)

1. Open the `esp32_gamepad` folder in VS Code (PlatformIO should detect
   `platformio.ini`).
2. First build downloads the toolchain + libraries (may take a while).
3. Use the PlatformIO buttons, or from a terminal in this folder:

```bash
pio run                 # compile
pio run -t upload       # flash
pio device monitor      # watch the serial log (115200 baud)
```

> If upload fails to start, hold **BOOT**, tap **RESET**, release **BOOT** to enter
> the bootloader, then upload again.

## USB serial note

`platformio.ini` sets `-DARDUINO_USB_CDC_ON_BOOT=1`, so `Serial` goes to the
**native USB-C** port (single-cable upload + log). Prefer the **UART** port
(CH340/CP2102)? Delete the two `-DARDUINO_USB_*` flags in `build_flags`.

## Pair with Windows

1. Power the board (USB is fine). Watch the log — it should print
   `[MPU] Initialised.`, the neutral offset and then
   `[BLE] Advertising as 'Cycle Bike Controller'...`.
2. Windows → **Settings → Bluetooth & devices → Add device → Bluetooth** →
   pick **Cycle Bike Controller**.
3. Verify with a gamepad tester (e.g. the web **Gamepad Tester** or
   [HIDTester](https://github.com/rhunecke/HIDTester) / [Gamepad_Tester](https://github.com/zoltcode/Gamepad_Tester)):
   - **Axis X** should swing as you tilt the sensor.
   - **Button 1** should light up when you press BOOT.

## Tuning (constants in `src/main.cpp`)

| Constant         | Meaning                                             |
|------------------|-----------------------------------------------------|
| `MAX_TILT_DEG`   | Tilt (°) that produces full steering (default 40°)  |
| `AXIS_DEADZONE`  | Ignore jitter around neutral (default 2000)         |
| `REPORT_PERIOD`  | BLE report interval in ms (default 20 → 50 Hz)      |
| `FILTER_ALPHA`   | Low-pass smoothing (bigger = snappier)              |
| `INVERT_STEER`   | Flip steering direction if it turns mirrored        |
| `PIN_I2C_SDA/SCL`, `PIN_BUTTON` | Pin map                          |

The neutral angle is measured automatically on every boot — **keep the bars
straight** during the first second after power-on.

## Library versions

- `ESP32-BLE-Gamepad` 0.8.0 (lemmingDev) — *Generic HID* mode
- `Adafruit MPU6050` 2.2.9
- Pulls in `NimBLE-Arduino` 2.6.x automatically

> Note: this library version uses `press()` / `release()` for buttons (there is
> **no** `setButton()`), and auto-report is disabled so we control the timing.

## What's next

On to **Step 2** (Godot input): add an Input Map action for `steer_left` /
`steer_right` on **Joypad Axis 0** and `jump` on **Joypad Button 0** (Godot
counts from 0, so HID button 1 → Godot button index 0).
