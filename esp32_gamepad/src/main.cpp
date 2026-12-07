/*
 * ============================================================================
 *  cycle_app :: Step 1 - ESP32-S3 as a Bluetooth (BLE) gamepad
 * ============================================================================
 *  Reads the handlebar tilt (Roll) from an MPU6050 (6-axis IMU) and maps it
 *  to the gamepad X axis. A push-button (default: the on-board BOOT button on
 *  GPIO0) acts as the "jump" button (gamepad BUTTON_1).
 *
 *  The PC / Godot then sees this board as a plain HID gamepad - no drivers.
 *
 *  ------------------------------------------------------------------------
 *  Default wiring (CONFIRM this matches your exact ESP32-S3 DevKit!) :
 *      MPU6050  VCC -> 3V3
 *      MPU6050  GND -> GND
 *      MPU6050  SDA -> GPIO 8
 *      MPU6050  SCL -> GPIO 9
 *      Button       -> GPIO 0   (on-board BOOT button, active LOW)
 *  ------------------------------------------------------------------------
 *
 *  Libraries (installed automatically from platformio.ini) :
 *      lemmingDev / ESP32-BLE-Gamepad   0.8.0
 *      Adafruit   / Adafruit MPU6050
 * ============================================================================
 */

#include <Arduino.h>
#include <Wire.h>
#include <Adafruit_MPU6050.h>
#include <Adafruit_Sensor.h>
#include <BleGamepad.h>

// ------------------------------- Pin map ------------------------------------
static const int PIN_I2C_SDA = 8;   // MPU6050 SDA
static const int PIN_I2C_SCL = 9;   // MPU6050 SCL
static const int PIN_BUTTON  = 0;   // BOOT button -> jump (active LOW)

// ------------------------------- Tunables -----------------------------------
static const float    MAX_TILT_DEG  = 40.0f;   // bar tilt that gives full steering
static const int16_t  AXIS_MAX      = 32767;   // full-scale HID axis value
static const int16_t  AXIS_DEADZONE = 2000;    // ignore small noise near neutral
static const uint32_t REPORT_PERIOD = 20;      // ms between BLE reports (50 Hz)
static const float    FILTER_ALPHA  = 0.30f;   // low-pass: bigger = snappier
static const bool     INVERT_STEER  = false;   // flip if turning feels mirrored

// ------------------------------- Globals ------------------------------------
BleGamepad      bleGamepad("Cycle Bike Controller", "HomeLab", 100);
Adafruit_MPU6050 mpu;

float    rollOffset   = 0.0f;   // neutral (bike upright) roll captured at boot
float    filteredRoll = 0.0f;   // low-pass filtered roll, degrees
bool     lastJump     = false;
uint32_t lastReport   = 0;

// ------------------------------- Helpers ------------------------------------
// Roll = rotation about the bike's forward axis, derived from the gravity
// vector measured by the accelerometer.
float readRollDeg() {
  sensors_event_t accel, gyro, temp;
  mpu.getEvent(&accel, &gyro, &temp);
  return atan2f(accel.acceleration.y, accel.acceleration.z) * 180.0f / PI;
}

// Average the sensor for ~1 s while the rider holds the bars straight.
void calibrateNeutral() {
  Serial.println(F("[MPU] Calibrating neutral - keep the bars straight..."));
  const int samples = 100;
  float sum = 0.0f;
  for (int i = 0; i < samples; i++) {
    sum += readRollDeg();
    delay(10);
  }
  rollOffset   = sum / samples;
  filteredRoll = 0.0f;
  Serial.print(F("[MPU] Neutral roll offset = "));
  Serial.print(rollOffset, 2);
  Serial.println(F(" deg"));
}

// ------------------------------- Setup --------------------------------------
void setup() {
  Serial.begin(115200);
  delay(400);
  Serial.println();
  Serial.println(F("=== cycle_app :: ESP32-S3 BLE bike controller ==="));

  pinMode(PIN_BUTTON, INPUT_PULLUP);

  // --- I2C + MPU6050 ---
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  if (!mpu.begin(0x68, &Wire)) {
    Serial.println(F("[MPU] Not found! Check SDA/SCL wiring & power. Halting."));
    while (true) delay(100);
  }
  mpu.setAccelerometerRange(MPU6050_RANGE_8_G);
  mpu.setGyroRange(MPU6050_RANGE_500_DEG);
  mpu.setFilterBandwidth(MPU6050_BAND_21_HZ);
  Serial.println(F("[MPU] Initialised."));

  calibrateNeutral();

  // --- BLE gamepad ---
  BleGamepadConfiguration config;
  config.setAutoReport(false);             // we push reports ourselves at a fixed rate
  config.setControllerType(CONTROLLER_TYPE_GAMEPAD);
  config.setButtonCount(4);                // buttons 1..4 (button 1 = jump)
  config.setWhichAxes(true, false, false,  // X only
                      false, false, false, false, false);
  config.setHatSwitchCount(0);
  bleGamepad.begin(&config);

  Serial.println(F("[BLE] Advertising as 'Cycle Bike Controller'. Pair it in Windows."));
}

// ------------------------------- Loop ---------------------------------------
void loop() {
  // 1) read + low-pass filter the tilt
  float roll = readRollDeg() - rollOffset;
  filteredRoll += FILTER_ALPHA * (roll - filteredRoll);

  // 2) map tilt -> X axis
  float norm = filteredRoll / MAX_TILT_DEG;
  if (INVERT_STEER) norm = -norm;
  norm = constrain(norm, -1.0f, 1.0f);
  int16_t axisX = (int16_t)(norm * AXIS_MAX);
  if (abs(axisX) < AXIS_DEADZONE) axisX = 0;

  // 3) jump button (active LOW)
  bool jump = (digitalRead(PIN_BUTTON) == LOW);

  if (bleGamepad.isConnected()) {
    if (millis() - lastReport >= REPORT_PERIOD) {
      lastReport = millis();

      bleGamepad.setAxes(axisX);            // X axis
      if (jump != lastJump) {               // only touch the button on change
        if (jump) bleGamepad.press(BUTTON_1);
        else      bleGamepad.release(BUTTON_1);
        lastJump = jump;
      }
      bleGamepad.sendReport();
    }
  } else {
    lastJump = false;   // forget button state while disconnected
  }

  delay(2);   // ~500 Hz sensor sampling
}
