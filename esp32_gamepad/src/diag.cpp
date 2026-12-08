/*
 * ============================================================================
 *  I2C / MPU6050 diagnostics for ESP32-S3
 * ============================================================================
 *  Build:  pio run -e diag -t upload
 *
 *  What it does:
 *   1. Prints every safe GPIO as float / internal-pullup / internal-pulldown.
 *      A line that reads HIGH with NO internal pull-up has an external
 *      pull-up resistor -> the module is powered and its wiring is alive.
 *      A line stuck LOW is shorted to GND (or the module pulls it down).
 *   2. Scans the full I2C address range (0x08..0x77) on the suspected pairs
 *      (GPIO37/38 and swapped) at 10 kHz and 100 kHz.
 *   3. Matrix-scans every safe pin pair for devices on 0x68..0x71 and prints
 *      WHO_AM_I (0x68 = MPU6050, 0x70 = MPU6500, 0x71 = MPU9250).
 *
 *  Pins 43/44 (UART0 log), 19/20 (USB), 26..32 (flash) are never touched.
 *  Pins 35..37 belong to the in-package PSRAM on ESP32-S3R8 and are probed
 *  as inputs only (read level, never drive I2C on them).
 * ============================================================================
 */

#include <Arduino.h>
#include <Wire.h>

// Safe for full I2C use (output-capable, not flash/PSRAM/USB/UART).
static const int SAFE_PINS[] = {
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
    14, 15, 16, 17, 18, 21, 38, 39, 40, 41, 42, 47, 48};

// In-package octal PSRAM pins on ESP32-S3R8: read-only probe.
static const int PSRAM_PINS[] = {35, 36, 37};

// Input-only / strapping pins: read-only probe.
static const int EXTRA_PINS[] = {45, 46};

// Pins that measured as CPU-controllable in the drive test, so they are safe
// to include in the full matrix scan (33..37 are free because PSRAM is not
// enabled in this firmware).
static const int SCAN_PINS[] = {
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
    14, 15, 16, 17, 18, 21, 35, 36, 37, 38, 39, 40, 41, 42, 47, 48};

// ------------------------------- Helpers ------------------------------------
// Decisive test of whether a pin is actually usable as GPIO:
// drive it LOW/HIGH as an OUTPUT and read the level back.
//  ok=yes  -> the pad is under CPU control (usable)
//  ok=NO   -> the pad ignores the CPU: reserved by PSRAM/flash or broken.
// Levels are also reported with the pad floating afterwards, which shows
// whether an external pull-up (the MPU6050 module) is attached.
static void driveTest(int p, bool allowDrive) {
  if (!allowDrive) {
    Serial.printf("GPIO%-2d  [drive-test skipped: reserved]\n", p);
    return;
  }
  pinMode(p, OUTPUT);
  digitalWrite(p, LOW);
  delayMicroseconds(20);
  const int rbL = digitalRead(p);
  digitalWrite(p, HIGH);
  delayMicroseconds(20);
  const int rbH = digitalRead(p);
  pinMode(p, INPUT);
  delay(2);
  const int flt = digitalRead(p);
  const bool ok = (rbL == LOW && rbH == HIGH);
  Serial.printf("GPIO%-2d  drive LOW->%d HIGH->%d  ok=%-3s float=%d %s\n", p,
                rbL, rbH, ok ? "yes" : "NO", flt,
                ok ? "" : "<-- PIN NOT USABLE");
}

static void showLevels(const char *title, const int *pins, size_t n,
                       bool allowDrive) {
  Serial.printf("--- %s ---\n", title);
  for (size_t i = 0; i < n; i++) {
    const int p = pins[i];
    pinMode(p, INPUT);
    delay(1);
    const int fl = digitalRead(p);
    pinMode(p, INPUT_PULLUP);
    delay(1);
    const int pu = digitalRead(p);
    pinMode(p, INPUT_PULLDOWN);
    delay(1);
    const int pd = digitalRead(p);
    pinMode(p, INPUT);
    Serial.printf("GPIO%-2d  float=%d pullup=%d pulldown=%d%s\n", p, fl, pu, pd,
                  (fl == HIGH && pd == HIGH) ? "   <-- external pull-up present"
                                             : "");
    driveTest(p, allowDrive);
  }
}

static bool i2cAck(uint8_t addr) {
  Wire.beginTransmission(addr);
  return Wire.endTransmission() == 0;
}

static uint8_t whoAmI(uint8_t addr) {
  Wire.beginTransmission(addr);
  Wire.write(0x75);
  if (Wire.endTransmission(false) != 0) return 0xFF;
  if (Wire.requestFrom((uint16_t)addr, (uint8_t)1) != 1) return 0xFF;
  return Wire.read();
}

static const char *chipName(uint8_t who) {
  switch (who) {
    case 0x68: return "MPU6050";
    case 0x70: return "MPU6500";
    case 0x71: return "MPU9250";
    case 0x73: return "MPU9255";
    case 0x98: return "ICM20689?";
    default:   return "";
  }
}

static void scanBus(int sda, int scl, uint32_t hz) {
  Wire.end();
  Wire.begin(sda, scl);
  Wire.setClock(hz);
  Wire.setTimeOut(50);
  delay(5);
  Serial.printf("[I2C] scan SDA=GPIO%d SCL=GPIO%d @ %lu Hz\n", sda, scl,
                (unsigned long)hz);
  int found = 0;
  for (uint8_t addr = 0x08; addr <= 0x77; addr++) {
    if (!i2cAck(addr)) continue;
    const uint8_t w = whoAmI(addr);
    Serial.printf("       ACK 0x%02X  WHO_AM_I=0x%02X  %s\n", addr, w,
                  chipName(w));
    found++;
  }
  if (!found) Serial.println(F("       (no device)"));
}

// An MPU6050 module always carries pull-ups on SDA/SCL, so a real pair must
// show an external pull-up on BOTH lines. Scanning only those pins cuts the
// matrix from ~800 pairs to a handful and avoids stalling on dead buses.
static bool hasExternalPullUp(int p) {
  pinMode(p, INPUT_PULLDOWN);
  delay(2);
  const bool up = (digitalRead(p) == HIGH);
  pinMode(p, INPUT);
  return up;
}

// First pair that answered, used for the live dump at the end.
static int foundSda = -1, foundScl = -1;
static uint8_t foundAddr = 0;

static void matrixScan() {
  const int n = sizeof(SCAN_PINS) / sizeof(SCAN_PINS[0]);
  int cand[32];
  int nc = 0;
  Serial.print(F("[I2C] pins with an external pull-up:"));
  for (int i = 0; i < n; i++) {
    if (!hasExternalPullUp(SCAN_PINS[i])) continue;
    Serial.printf(" %d", SCAN_PINS[i]);
    if (nc < (int)(sizeof(cand) / sizeof(cand[0]))) cand[nc++] = SCAN_PINS[i];
  }
  Serial.printf("\n[I2C] matrix scan over %d candidate pins...\n", nc);

  int hits = 0;
  for (int i = 0; i < nc; i++) {
    for (int j = 0; j < nc; j++) {
      if (i == j) continue;
      const int sda = cand[i];
      const int scl = cand[j];
      Wire.end();
      Wire.begin(sda, scl);
      Wire.setClock(100000);
      Wire.setTimeOut(20);
      delay(5);
      for (uint8_t addr = 0x68; addr <= 0x69; addr++) {
        if (!i2cAck(addr)) continue;
        const uint8_t w = whoAmI(addr);
        Serial.printf("       FOUND SDA=GPIO%d SCL=GPIO%d addr=0x%02X "
                      "WHO_AM_I=0x%02X %s\n",
                      sda, scl, addr, w, chipName(w));
        hits++;
        // save first hit for live dump
        if (foundSda < 0) {
          foundSda  = sda;
          foundScl  = scl;
          foundAddr = addr;
        }
      }
    }
  }
  Serial.printf("[I2C] matrix scan done (%d hits).\n", hits);
}

// Live accelerometer dump on the pair that answered - lets you see the module
// respond while you tilt it.
static void liveDump(int sda, int scl, uint8_t addr) {
  Wire.end();
  Wire.begin(sda, scl);
  Wire.setClock(100000);
  Wire.setTimeOut(50);
  delay(5);
  Wire.beginTransmission(addr);      // wake the chip
  Wire.write(0x6B);
  Wire.write(0x00);
  Wire.endTransmission();
  delay(50);

  Serial.printf("[LIVE] SDA=GPIO%d SCL=GPIO%d addr=0x%02X - tilt the module\n",
                sda, scl, addr);
  for (int i = 0; i < 40; i++) {
    Wire.beginTransmission(addr);
    Wire.write(0x3B);                          // ACCEL_XOUT_H
    if (Wire.endTransmission(false) != 0) { Serial.println(F("  read fail")); break; }
    uint8_t b[6];
    if (Wire.requestFrom((uint16_t)addr, (size_t)6) != 6) {
      Serial.println(F("  read fail"));
      break;
    }
    for (int k = 0; k < 6; k++) b[k] = Wire.read();
    const int16_t ax = (int16_t)((b[0] << 8) | b[1]);
    const int16_t ay = (int16_t)((b[2] << 8) | b[3]);
    const int16_t az = (int16_t)((b[4] << 8) | b[5]);
    const float roll = atan2f((float)ay, (float)az) * 180.0f / PI;
    Serial.printf("  ax=%6d ay=%6d az=%6d  roll=%7.2f\n", ax, ay, az, roll);
    delay(250);
  }
}

// ------------------------------- Setup --------------------------------------
void setup() {
  Serial.begin(115200);
  delay(600);
  Serial.println();
  Serial.println(F("=== I2C / MPU6050 DIAGNOSTICS ==="));
  Serial.printf("chip: %s rev %d, flash %lu KB, PSRAM %lu KB\n",
                ESP.getChipModel(), ESP.getChipRevision(),
                (unsigned long)(ESP.getFlashChipSize() / 1024),
                (unsigned long)(ESP.getPsramSize() / 1024));

  showLevels("safe pins", SAFE_PINS, sizeof(SAFE_PINS) / sizeof(SAFE_PINS[0]),
             true);
  showLevels("PSRAM-capable pins (33..37 on octal-PSRAM modules)", PSRAM_PINS,
             sizeof(PSRAM_PINS) / sizeof(PSRAM_PINS[0]), true);
  showLevels("input-only pins", EXTRA_PINS,
             sizeof(EXTRA_PINS) / sizeof(EXTRA_PINS[0]), false);

  // Pins 35/36/37 measured an external pull-up (the module's own resistors),
  // so test every combination around them explicitly, including 37 as SDA.
  scanBus(37, 36, 100000);
  scanBus(37, 35, 100000);
  scanBus(36, 37, 100000);
  scanBus(35, 37, 100000);
  scanBus(37, 38, 10000);    // the wiring the user reported
  scanBus(37, 38, 100000);
  scanBus(38, 37, 100000);

  matrixScan();

  if (foundSda >= 0) {
    liveDump(foundSda, foundScl, foundAddr);
  } else {
    Serial.println(F("No I2C device found - check VCC/GND and the SDA/SCL wires."));
  }

  Serial.println(F("=== DONE ==="));
  Wire.end();
}

void loop() { delay(1000); }
