# ESP32-S3 BLE Bike Controller (Step 1)

Firmware that turns an **ESP32-S3 + MPU6050** into a **Bluetooth (BLE) gamepad**.
Handlebar **tilt (Roll)** drives the gamepad **X axis**; the **BOOT button** is the
**jump** button (gamepad button 1). The PC/Godot then sees a plain HID gamepad —
no drivers, no Python.

```
MPU6050 --(I2C)--> ESP32-S3 --(BLE HID)--> Windows --> Godot
```

## Wiring (verified on this board by `src/diag.cpp`)

| MPU6050 (clone) | ESP32-S3 | Notes                                          |
|-----------------|----------|------------------------------------------------|
| VCC             | 3V3      | 3.3 V only                                     |
| GND             | GND      | common ground                                  |
| SDA             | GPIO 36  | auto-detected at boot                          |
| SCL             | GPIO 37  | auto-detected at boot                          |
| AD0             | GND      | → I2C address 0x68                             |
| INT             | GPIO 45  | not used (polled mode)                         |
| XCL/XDA         | —        | aux I2C for a compass — leave unconnected      |
| —               | GPIO 0   | BOOT button, active LOW (jump)                 |

| INMP441 mic | ESP32-S3 | Notes                                              |
|-------------|----------|----------------------------------------------------|
| VDD         | 3V3      | 3.3 V only                                         |
| GND         | GND      | common ground                                      |
| SD          | GPIO 19  | ⚠ native USB D− — see warning below                |
| SCK         | GPIO 20  | ⚠ native USB D+ — I2S bit clock (BCLK)             |
| WS          | GPIO 21  | I2S word clock (LRCLK)                             |
| L/R         | GPIO 47  | channel select (measured: data lands on LEFT)      |

> ### ⚠ GPIO 19/20 conflict
> On the ESP32-S3 these two pins **are** the native USB connector (D−/D+).
> They work as I2S only because the native USB stack is **disabled** — there is
> deliberately no `-DARDUINO_USB_CDC_ON_BOOT=1` in `platformio.ini`, and the
> serial log goes out over UART0 (CH343 → `COM6`).
> **Do not** re-enable native USB and **do not** flash through the board's
> USB-C socket while the mic is wired to 19/20 — use the UART port.

> The firmware picks the active mic channel automatically by measuring the
> energy of both channels at boot, so it keeps working even though this
> module reports the opposite of what the L/R wire suggests.

> **This module is an MPU6050 clone.** It answers on `0x68` but reports
> `WHO_AM_I = 0x74` instead of `0x68`, so the Adafruit driver rejects it.
> The firmware therefore talks to the chip directly through `Wire`
> (register-compatible), and the boot check accepts the chip when it ACKs and
> returns live accelerometer samples instead of checking `WHO_AM_I`.

> At startup the firmware probes 26 candidate SDA/SCL pin pairs (this pair
> first, both wire orders) and uses the first one where a chip ACKs on
> `0x68/0x69` and returns changing samples. The detected wiring is printed on
> the serial log, so you don't need to guess constants.

Any button between **GPIO 0** and **GND** works as "jump" (the on-board BOOT
button already does this).

## Build & flash (VS Code + PlatformIO)

1. Open the `esp32_gamepad` folder in VS Code (PlatformIO should detect
   `platformio.ini`).
2. First build downloads the toolchain + libraries (may take a while).
3. Use the PlatformIO buttons, or from a terminal in this folder:

```bash
pio run -e esp32-s3-devkitc-1                 # compile the gamepad
pio run -e esp32-s3-devkitc-1 -t upload       # flash it
pio device monitor                            # serial log, 115200 baud

pio run -e diag -t upload                     # hardware diagnostics only
```

> If upload fails to start, hold **BOOT**, tap **RESET**, release **BOOT** to enter
> the bootloader, then upload again.

## USB serial note

The board is wired/flashed through its **UART port** (CH343 → `COM6`), so the
`-DARDUINO_USB_*` flags are **disabled** in `platformio.ini` and `Serial`
prints to UART0 (GPIO 43/44).

**Keep them disabled.** The INMP441 sits on GPIO 19/20, which are the native
USB data lines — enabling native USB would take those pins away from I2S.

> GPIO 43/44 carry the log, so the I2C pin scanner never probes them.

## Hardware check at boot

Every start the firmware prints what it found, e.g.:

```
[I2C] SDA=GPIO36 SCL=GPIO37 : ACK 0x68  WHO_AM_I=0x74  MPU6050 clone  <-- alive!
[MIC] I2S0 up: BCLK=GPIO20 LRCLK=GPIO21 DIN=GPIO19 @ 16000 Hz
[MIC] channel energy L=83725993 R=2526424 over 1024 frames -> using LEFT
[MIC] LEFT stats: mean=12974  min=-426935  max=270336  (full scale +/-8388607)
```

and then once a second a live line with the microphone peak level:

```
[MPU] tilt= -25.86 deg  filt= -0.03 deg  steer=     0  jump=0  mic=  3%
```

`mic=` is the peak amplitude in % of full scale — clap or speak near the mic
and it should jump. `mean` near 0 with a symmetric min/max confirms the data
is real AC audio rather than a stuck line.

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
| `DEBUG_MPU`      | Print the live tilt/mic line every second           |
| `MIC_SAMPLE_RATE`| Mic sample rate (default 16000 Hz)                  |
| `CANDIDATE_PINS`, `PIN_BUTTON`, `PIN_MIC_*` | Pin map (I2C SDA/SCL auto-detected) |

The neutral angle is measured automatically on every boot — **keep the bars
straight** during the first second after power-on.

## Library versions

- `ESP32-BLE-Gamepad` 0.8.0 (lemmingDev) — *Generic HID* mode
- Pulls in `NimBLE-Arduino` 2.6.x automatically

> No sensor libraries are used: the MPU6050 clone is read through `Wire` and
> the INMP441 through the ESP-IDF legacy `driver/i2s.h` driver. The Adafruit
> MPU6050 library is not an option here because it rejects `WHO_AM_I != 0x68`.

## What's next

On to **Step 2** (Godot input): add an Input Map action for `steer_left` /
`steer_right` on **Joypad Axis 0** and `jump` on **Joypad Button 0** (Godot
counts from 0, so HID button 1 → Godot button index 0).
