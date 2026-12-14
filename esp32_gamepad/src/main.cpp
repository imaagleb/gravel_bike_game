/*
 * ============================================================================
 *  cycle_app :: Step 1 - ESP32-S3 as a Bluetooth (BLE) gamepad
 * ============================================================================
 *  Reads the handlebar horizontal rotation (yaw) from an MPU6050 (6-axis IMU) and maps it
 *  to the gamepad X axis. A push-button (default: the on-board BOOT button on
 *  GPIO0) resets the steering center.
 *
 *  The PC / Godot then sees this board as a plain HID gamepad - no drivers.
 *
 *  ------------------------------------------------------------------------
 *  Wiring of THIS build (found by the hardware diagnostics in src/diag.cpp):
 *      MPU6050  VCC -> 3V3
 *      MPU6050  GND -> GND
 *      MPU6050  SDA -> GPIO 36
 *      MPU6050  SCL -> GPIO 37
 *      MPU6050  AD0 -> GND            (I2C address 0x68)
 *      MPU6050  INT -> GPIO 45        (not used, polled instead)
 *      Button       -> GPIO 0         (on-board BOOT button, active LOW)
 *
 *  Do not wire anything to GPIO 43/44 (UART0 = the serial log), 19/20 (USB
 *  D-/D+) or 26..32 (SPI flash). 45/46 are input-only.
 *
 *  The chip on this module answers WHO_AM_I = 0x74, i.e. it is a Chinese
 *  MPU6050 CLONE (a genuine MPU6050 returns 0x68). The Adafruit driver
 *  rejects anything but 0x68, so the sensor is read directly through Wire
 *  below - the register map of the clone is MPU6050-compatible.
 *
 *  Boot still verifies the bus: it probes the pin pairs below, keeps the
 *  first pair where a chip ACKs on 0x68/0x69 and returns changing raw
 *  samples, and prints the working wiring on the serial log.
 *  ------------------------------------------------------------------------
 *
 *  Libraries (installed automatically from platformio.ini) :
 *      lemmingDev / ESP32-BLE-Gamepad   0.8.0
 * ============================================================================
 */

#include <Arduino.h>
#include <USB.h>
#include <USBHIDGamepad.h>
USBHIDGamepad usbPad;
#include <Wire.h>
#include <NimBLEDevice.h>
#include "driver/i2s.h"   // ESP-IDF legacy I2S driver (RX for the INMP441)


// ------------------------------- Pin map ------------------------------------
// Wiring of this build (proven by diagnostics). setup() still probes
// CANDIDATE_PINS and overwrites i2cSda/i2cScl/mpuAddr with what answers.
static const int PIN_I2C_SDA = 36;  // MPU6050 SDA
static const int PIN_I2C_SCL = 37;  // MPU6050 SCL
static const int PIN_BUTTON  = 0;   // BOOT button -> center (active LOW)

// INMP441 I2S microphone.
// WARNING: GPIO 19/20 are the ESP32-S3 native USB pins (USB_D-/USB_D+).
// They work as I2S only because the native USB stack is DISABLED
// (no -DARDUINO_USB_CDC_ON_BOOT in platformio.ini). Never re-enable it while
// the mic is wired here, and never flash via the native USB-C socket.
static const int PIN_MIC_SD  = 19;  // SD  -> mic data out  (I2S DIN)
static const int PIN_MIC_SCK = 20;  // SCK -> bit clock     (I2S BCLK)
static const int PIN_MIC_WS  = 21;  // WS  -> word clock    (I2S LRCLK)
static const int PIN_MIC_LR  = 47;  // L/R channel select (read-only, tells us which side to expect)


int      i2cSda  = PIN_I2C_SDA;     // pins really in use (set by auto-detect)
int      i2cScl  = PIN_I2C_SCL;
uint8_t  mpuAddr = 0x68;            // 0x68 (AD0 low) or 0x69 (AD0 high)

// ----------------  --------------- Tunables -----------------------------------
static constexpr float FULL_LOCK = 32.f;
static constexpr float CENTER_ZONE = 1.5f;
static constexpr uint32_t REPORT_PERIOD = 10;
static constexpr bool INVERT_STEER = false;

// ------------------------------- Globals ------------------------------------
static NimBLECharacteristic *angleCharacteristic;
static const char *STEERING_SERVICE = "6a15ca10-8f42-4cc7-98e5-34cdb00c06c0";
static const char *ANGLE_CHARACTERISTIC = "6a15ca11-8f42-4cc7-98e5-34cdb00c06c0";


float gyroBias = 0.f;
float yaw = 0.f;
uint32_t lastReport = 0;

// --------------------------- I2C auto-detection -----------------------------
// Pin pairs probed at boot: this build's wiring first, then common ESP32-S3
// pairs. NEVER include GPIO 19/20 (native USB / mic SCK+SD), 21 (mic WS),
// 43/44 (UART0 = Serial log), 45/46 (strapping / input-only), 47/48 (mic L/R
// and the on-board LED).
struct I2cPins { uint8_t sda; uint8_t scl; };

static const I2cPins CANDIDATE_PINS[] = {
    {36, 37},  {37, 36},              // this build: SDA=36, SCL=37
    {8,  9},   {9,  8},               // ESP32-S3-DevKitC-1 default
    {10, 11},  {11, 10},
    {12, 13},  {13, 12},
    {14, 15},  {15, 14},
    {1,  2},   {2,  1},
    {4,  5},   {5,  4},
    {5,  6},   {6,  5},
    {6,  7},   {7,  6},
    {16, 17},  {17, 16},
    {38, 39},  {39, 38},
    {40, 41},  {41, 40},
};

// Switch the Wire bus to a specific pin pair.
// The GPIO matrix / I2C driver of the ESP32-S3 needs a few ms after begin()
// before the first transaction is reliable, and on some pairs the very first
// begin() on a cold boot does not take effect - hence the re-init + retry in
// autoDetectMpu().
static void i2cUsePins(int sda, int scl) {
  Wire.end();
  Wire.begin(sda, scl);
  Wire.setClock(100000);
  Wire.setTimeOut(50);
  delay(5);
  Wire.end();               // some pairs only answer after a 2nd init
  Wire.begin(sda, scl);
  Wire.setClock(100000);
  Wire.setTimeOut(50);
  delay(5);
}

// Low-level I2C helpers (register-level access, clone-friendly).
static bool i2cProbe(uint8_t addr) {
  Wire.beginTransmission(addr);
  return Wire.endTransmission() == 0;
}

// Probe with retries: right after a hard reset the clone can miss the very
// first transactions on a freshly (re)initialised bus.
static bool i2cProbeRetry(uint8_t addr) {
  for (int attempt = 0; attempt < 3; attempt++) {
    if (i2cProbe(addr)) return true;
    delay(5);
  }
  return false;
}

static uint8_t i2cReadReg(uint8_t addr, uint8_t reg) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return 0xFF;
  if (Wire.requestFrom((uint16_t)addr, (uint8_t)1) != 1) return 0xFF;
  return Wire.read();
}

static void i2cWriteReg(uint8_t addr, uint8_t reg, uint8_t val) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  Wire.write(val);
  Wire.endTransmission();
}

// Wake the MPU6050 clone (reset + disable sleep + accel 8G + gyro 500dps).
static void mpuWake(uint8_t addr) {
  i2cWriteReg(addr, 0x6B, 0x80);   // PWR_MGMT_1: reset
  delay(100);
  i2cWriteReg(addr, 0x6B, 0x00);   // wake, clock=auto
  i2cWriteReg(addr, 0x1C, 0x08);   // ACCEL_CONFIG: +/- 8G
  i2cWriteReg(addr, 0x1B, 0x08);   // GYRO_CONFIG: +/- 500 dps
  i2cWriteReg(addr, 0x1A, 0x03);   // CONFIG: DLPF 21 Hz
}

// Read 6 raw accel samples; returns false if all are 0 or 0xFFFF.
static bool mpuReadAccel(uint8_t addr, int16_t *ax, int16_t *ay, int16_t *az) {
  Wire.beginTransmission(addr);
  Wire.write(0x3B);                 // ACCEL_XOUT_H
  if (Wire.endTransmission(false) != 0) return false;
  uint8_t buf[6];
  if (Wire.requestFrom((uint16_t)addr, (size_t)6) != 6) return false;
  for (int i = 0; i < 6; i++) buf[i] = Wire.read();
  *ax = (buf[0] << 8) | buf[1];
  *ay = (buf[2] << 8) | buf[3];
  *az = (buf[4] << 8) | buf[5];
  return true;
}

// True if the chip answers and returns realistic accel values.
static bool mpuLooksAlive(uint8_t addr) {
  mpuWake(addr);
  delay(50);
  int16_t ax1, ay1, az1, ax2, ay2, az2;
  if (!mpuReadAccel(addr, &ax1, &ay1, &az1)) return false;
  delay(10);
  if (!mpuReadAccel(addr, &ax2, &ay2, &az2)) return false;
  bool data1 = (ax1 != 0 && ax1 != 0xFFFF) || (ay1 != 0 && ay1 != 0xFFFF);
  bool data2 = (ax2 != 0 && ax2 != 0xFFFF) || (ay2 != 0 && ay2 != 0xFFFF);
  bool changed = (ax1 != ax2) || (ay1 != ay2) || (az1 != az2);
  return data1 && data2 && changed;
}

// Probe every candidate pair; on success store working pins/address and
// leave Wire configured. Verbose mode prints every pair tried.
static bool autoDetectMpu(bool verbose) {
  for (const I2cPins &p : CANDIDATE_PINS) {
    if (verbose) Serial.printf("[I2C] SDA=GPIO%-2u SCL=GPIO%-2u : ", p.sda, p.scl);
    i2cUsePins(p.sda, p.scl);
    for (uint8_t addr = 0x68; addr <= 0x69; addr++) {
      if (!i2cProbeRetry(addr)) continue;
      uint8_t who = i2cReadReg(addr, 0x75);             // WHO_AM_I
      const char *name = who == 0x68 ? "MPU6050" :
                         who == 0x74 ? "MPU6050 clone" : "unknown";
      if (verbose) Serial.printf("ACK 0x%02X  WHO_AM_I=0x%02X  %s",
                                 addr, who, name);
      if (mpuLooksAlive(addr)) {
        if (verbose) Serial.println(F("  <-- alive!"));
        i2cSda  = p.sda;
        i2cScl  = p.scl;
        mpuAddr = addr;
        return true;
      }
      if (verbose) Serial.println(F("  not alive"));
    }
    if (verbose) Serial.println(F("no device"));
  }
  return false;
}

// ---------------------------- INMP441 microphone ----------------------------
// The mic is an I2S slave: the ESP32-S3 must generate BCLK + LRCLK.
// INMP441 puts 24 valid bits in the top of a 32-bit slot, MSB first, Philips
// timing. Which half of the stereo frame carries data is decided by the L/R
// wire, so we measure both channels and keep the one that has signal.
static const i2s_port_t MIC_PORT         = I2S_NUM_0;
static const uint32_t   MIC_SAMPLE_RATE  = 16000;   // 16 kHz, plenty for voice
static const size_t     MIC_CHUNK_FRAMES = 256;     // 16 ms per drain

static bool     micReady        = false;
static bool     micRightChannel = true;   // set by micDetectChannel()
static int32_t  micPeak         = 0;      // peak |sample| since last report

static bool micInit() {
  i2s_config_t cfg = {};
  cfg.mode                 = (i2s_mode_t)(I2S_MODE_MASTER | I2S_MODE_RX);
  cfg.sample_rate          = MIC_SAMPLE_RATE;
  cfg.bits_per_sample      = I2S_BITS_PER_SAMPLE_32BIT;
  cfg.channel_format       = I2S_CHANNEL_FMT_RIGHT_LEFT;   // 32-bit slots x2
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;    // Philips
  cfg.intr_alloc_flags     = 0;
  cfg.dma_buf_count        = 8;
  cfg.dma_buf_len          = 256;
  cfg.use_apll             = false;
  cfg.tx_desc_auto_clear   = false;

  if (i2s_driver_install(MIC_PORT, &cfg, 0, NULL) != ESP_OK) return false;

  i2s_pin_config_t pins = {};
  pins.mck_io_num    = I2S_PIN_NO_CHANGE;   // INMP441 needs no MCLK
  pins.bck_io_num    = PIN_MIC_SCK;
  pins.ws_io_num     = PIN_MIC_WS;
  pins.data_out_num  = I2S_PIN_NO_CHANGE;   // RX only
  pins.data_in_num   = PIN_MIC_SD;
  if (i2s_set_pin(MIC_PORT, &pins) != ESP_OK) {
    i2s_driver_uninstall(MIC_PORT);
    return false;
  }
  i2s_zero_dma_buffer(MIC_PORT);
  return true;
}

// Read one stereo chunk; returns the number of frames actually read.
static size_t micReadChunk(int32_t *stereo, size_t frames, uint32_t timeoutMs) {
  size_t got = 0;
  if (i2s_read(MIC_PORT, stereo, frames * 2 * sizeof(int32_t), &got,
               pdMS_TO_TICKS(timeoutMs)) != ESP_OK) return 0;
  return got / (2 * sizeof(int32_t));
}

// Measure both channels for ~100 ms and pick the one carrying data.
static void micDetectChannel() {
  static int32_t buf[64 * 2];
  uint64_t energyL = 0, energyR = 0;
  int64_t  dcL = 0;
  int32_t  minL = 0, maxL = 0;
  int frames = 0;
  int32_t first[6] = {0};
  bool gotFirst = false;

  for (int round = 0; round < 16; round++) {
    size_t n = micReadChunk(buf, 64, 50);
    for (size_t i = 0; i < n; i++) {
      int32_t l = buf[i * 2] >> 8;      // 24-bit data in the top bits
      int32_t r = buf[i * 2 + 1] >> 8;
      energyL += abs(l);
      energyR += abs(r);
      dcL     += l;
      if (l < minL) minL = l;
      if (l > maxL) maxL = l;
      if (!gotFirst && frames < 6) { first[frames] = l; gotFirst = true; }
      frames++;
    }
    delay(5);
  }
  micRightChannel = (energyR >= energyL);
  Serial.printf("[MIC] channel energy L=%llu R=%llu over %d frames -> using %s\n",
                (unsigned long long)energyL, (unsigned long long)energyR, frames,
                micRightChannel ? "RIGHT" : "LEFT");

  // Sanity check: real microphone data is AC-coupled (mean near zero) and
  // swings both ways. A stuck/wiring fault shows constant or saturated values.
  const float meanL = frames ? (float)dcL / frames : 0.0f;
  Serial.printf("[MIC] LEFT stats: mean=%.0f  min=%ld  max=%ld  (full scale +/-8388607)\n",
                meanL, (long)minL, (long)maxL);
  Serial.print(F("[MIC] first samples:"));
  for (int i = 0; i < 6; i++) Serial.printf(" %ld", (long)first[i]);
  Serial.println();
  if (frames == 0) {
    Serial.println(F("[MIC] WARNING: no I2S frames at all - check SCK->GPIO20, WS->GPIO21."));
  } else if (energyL + energyR == 0) {
    Serial.println(F("[MIC] WARNING: both channels silent - check SD->GPIO19, VCC/GND."));
  } else if (minL == maxL) {
    Serial.println(F("[MIC] WARNING: samples never change - data line stuck?"));
  }
  if (micRightChannel != (digitalRead(PIN_MIC_LR) == HIGH)) {
    Serial.println(F("[MIC] NOTE: active channel differs from the L/R wire level;"));
    Serial.println(F("       trusting the measured energy."));
  }
}

// Drain the DMA and track the peak amplitude. Call often from loop().
static void micUpdate() {
  if (!micReady) return;
  static int32_t buf[MIC_CHUNK_FRAMES * 2];
  size_t n = micReadChunk(buf, MIC_CHUNK_FRAMES, 0);   // non-blocking
  const size_t step = micRightChannel ? 1 : 0;
  for (size_t i = step; i < n * 2; i += 2) {
    int32_t s = buf[i] >> 8;
    int32_t a = abs(s);
    if (a > micPeak) micPeak = a;
  }
}

// Peak of the last window as 0..100 (% of full scale). Resets the peak.
static int micLevelPercent() {
  int32_t p = micPeak;
  micPeak = 0;
  return (int)(p / 8388L);   // 24-bit full scale = 8388607 -> 0..100
}

// ------------------------------- Helpers ------------------------------------
// GYRO_ZOUT_H/L, +/-500 degrees/s. Board component side faces up.
static bool readZ(float &rate) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(0x47);
  if (Wire.endTransmission(false) != 0 ||
      Wire.requestFrom((uint16_t)mpuAddr, (size_t)2) != 2) return false;
  const uint8_t high = Wire.read();
  const int16_t raw = (high << 8) | Wire.read();
  rate = raw / 65.5f;
  return true;
}

static void calibrateNeutral() {
  float sum = 0, rate;
  unsigned count = 0;
  while (count < 350) {
    if (!readZ(rate) || fabsf(rate) > 10.f ||
        (count && fabsf(rate - sum / count) > 2.5f)) {
      count = 0;
      sum = 0;
    } else {
      sum += rate;
      ++count;
    }
    delay(4);
  }
  gyroBias = sum / count;
  yaw = 0;
}

// ------------------------------- Setup --------------------------------------
void setup() {
  USB.productName("Cycle Bike Controller");
  usbPad.begin();
  Serial.begin(115200);
  USB.begin();
  uint32_t serialWait = millis();
  while (!Serial && millis() - serialWait < 500) delay(10);  // wait for USB CDC host
  delay(200);
  Serial.println();
  Serial.println(F("=== cycle_app :: ESP32-S3 BLE bike controller ==="));

  pinMode(PIN_BUTTON, INPUT_PULLUP);

  // --- I2C + MPU6050: first find the real wiring, then initialise ---
  Serial.printf("[I2C] Probing %u SDA/SCL pin pairs for an MPU6050...\n",
                (unsigned)(sizeof(CANDIDATE_PINS) / sizeof(CANDIDATE_PINS[0])));
  bool firstScan = true;
  while (!autoDetectMpu(firstScan)) {
    firstScan = false;
    Serial.println(F("[I2C] MPU6050 not found on any known pin pair."));
    Serial.println(F("      Expected: VCC->3V3, GND->GND, SDA->GPIO36, SCL->GPIO37."));
    Serial.println(F("      Also check AD0 (GND = 0x68) and that SDA/SCL are not swapped."));
    Serial.println(F("      NOTE: some clones report WHO_AM_I != 0x68 — that's OK."));
    Serial.println(F("      Retrying in 5 s..."));
    delay(5000);
  }
  // Wire is already configured for the detected pair inside autoDetectMpu.
  Serial.println(F("[I2C] MPU6050 detected. Working wiring:"));
  Serial.println(F("      MPU6050 VCC -> ESP32-S3 3V3"));
  Serial.println(F("      MPU6050 GND -> ESP32-S3 GND"));
  Serial.printf( "      MPU6050 SDA -> ESP32-S3 GPIO%d\n", i2cSda);
  Serial.printf( "      MPU6050 SCL -> ESP32-S3 GPIO%d\n", i2cScl);
  Serial.printf( "      I2C address 0x%02X\n", mpuAddr);

  mpuWake(mpuAddr);
  delay(50);
  Serial.printf("[MPU] Initialised (addr 0x%02X, WHO_AM_I=0x%02X).\n",
                mpuAddr, i2cReadReg(mpuAddr, 0x75));

  calibrateNeutral();

  // Native USB needs GPIO19/20 for data.
#ifdef ENABLE_I2S_MIC
  pinMode(PIN_MIC_LR, INPUT);                 // channel select, driven externally
  Serial.printf("[MIC] L/R (GPIO%d) reads %d -> expecting %s channel\n",
                PIN_MIC_LR, digitalRead(PIN_MIC_LR),
                digitalRead(PIN_MIC_LR) ? "RIGHT" : "LEFT");
  if (micInit()) {
    micReady = true;
    Serial.printf("[MIC] I2S%d up: BCLK=GPIO%d LRCLK=GPIO%d DIN=GPIO%d @ %lu Hz\n",
                  (int)MIC_PORT, PIN_MIC_SCK, PIN_MIC_WS, PIN_MIC_SD,
                  (unsigned long)MIC_SAMPLE_RATE);
    micDetectChannel();
  } else {
    Serial.println(F("[MIC] I2S init FAILED (pins busy?)."));
  }


#endif
  NimBLEDevice::init("Gravel Bar");
  auto server = NimBLEDevice::createServer();
  server->advertiseOnDisconnect(true);
  auto service = server->createService(STEERING_SERVICE);
  angleCharacteristic = service->createCharacteristic(ANGLE_CHARACTERISTIC, NIMBLE_PROPERTY::NOTIFY);
  service->start();
  auto advertising = NimBLEDevice::getAdvertising();
  advertising->addServiceUUID(STEERING_SERVICE);
  advertising->enableScanResponse(true);
  advertising->setName("Gravel Bar");
  advertising->start();

}

// ------------------------------- Loop ---------------------------------------
void loop() {
  static uint32_t lastUs = 0, lastPress = 0, lastDebug = 0;
  static bool centering = false;
  const uint32_t now = millis();
  const uint32_t us = micros();
  const float dt = (us - lastUs) * 1e-6f;
  lastUs = us;
  float raw = 0;
  const bool valid = readZ(raw);
  if (digitalRead(PIN_BUTTON) == LOW) {
    lastPress = now;
    centering = true;
  }
  if (centering) {
    // Ignore movement from pressing and releasing the physical button.
    yaw = 0.f;
    if (now - lastPress >= 300) centering = false;
  } else if (valid && dt < .05f) {
    const float rate = raw - gyroBias;
    // Learn slow thermal drift only while stationary. Holding a turn
    // must preserve the angle, even with zero angular velocity.
    if (fabsf(rate) < .45f) gyroBias += rate * dt * .4f;
    else yaw -= rate * dt;  // clockwise as viewed from above = right
  }

  float axis = constrain((fabsf(yaw) - CENTER_ZONE) / (FULL_LOCK - CENTER_ZONE), 0.f, 1.f);
  if ((yaw < 0) != INVERT_STEER) axis = -axis;
  if (!valid || fabsf(yaw) > 90.f) axis = 0;
  if (now - lastReport >= REPORT_PERIOD) {
    lastReport = now;
    if (USB) usbPad.send(lroundf(axis * 127), 0, 0, 0, 0, 0, 0, 0);
    // Signed centidegrees and normalized steering. Invalid readings
    // are explicit so a disconnected MPU cannot leave a turn latched.
    if (NimBLEDevice::getServer()->getConnectedCount()) {
      const int16_t angle = !valid ? INT16_MIN : fabsf(yaw) > 90.f ? INT16_MAX : (int16_t)lroundf(yaw * 100);
      const int16_t packet[] = {angle, (int16_t)lroundf(axis * 32767)};
      angleCharacteristic->notify(reinterpret_cast<const uint8_t*>(packet), sizeof(packet));
    }
  }
  if (Serial && now - lastDebug >= 200) {
    lastDebug = now;
    Serial.printf("MPU SDA=%d SCL=%d ok=%d Z=%.2f bias=%.2f yaw=%.2f X=%.3f\n",
                  i2cSda, i2cScl, valid, raw, gyroBias, yaw, axis);
  }
  delay(2);
}
