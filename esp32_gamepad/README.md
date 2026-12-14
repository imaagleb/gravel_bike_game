# ESP32-S3 handlebar steering

Mount the MPU6050 flat, component side up. Turn the bars horizontally.
Clockwise rotation steers to the right. Only the Z gyro
contributes to steering. The accelerometer is used during chip discovery.

1. Power the ESP32-S3 and enable Bluetooth on the PC. The game connects
   directly to **Gravel Bar** via BLE. No Windows pairing is required.
2. Hold the bars straight and still for the first 3 seconds. Calibration
   needs about 1.5 seconds of quiet samples after the sensor starts.
3. Click **Подключить** under **Датчик угла руля**. Check the angle in the menu. Use free ride
   for manual steering. The guided coast route steers automatically.
4. Tap **BOOT** with the bars straight and wait 0.3 seconds to recenter.
   Use Space to jump. The gyro measures relative rotation,
   so occasional recentering may be needed after temperature changes.

The center dead zone is 1.5 degrees. Full steering is 32 degrees to either
side. Adjust FULL_LOCK, CENTER_ZONE and INVERT_STEER in src/main.cpp.
The device sends a BLE notification every 10 ms. The bridge reads two
little-endian signed 16-bit integers for centidegrees and steering scaled
by 32767. Steering returns to zero after 250 ms without updates.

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
| —               | GPIO 0   | BOOT button, active LOW (center)               |

The existing I2S microphone wiring conflicts with native USB on GPIO19/20.
Leave those pins free for USB. Microphone initialization is disabled.
The firmware probes the primary I2C pair first, then alternative pairs.
It reads registers directly for compatibility with the 0x74 variant.

## PlatformIO

Run from esp32_gamepad with the main environment selected.

```powershell
pio run -e esp32-s3-devkitc-1
pio run -e esp32-s3-devkitc-1 -t upload
pio device monitor -b 115200
```

If necessary hold BOOT, tap RESET and release BOOT to enter download mode.
After flashing, tap RESET with BOOT released if the board stays in the
bootloader. The serial port number may change when the USB gamepad starts.
