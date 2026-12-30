#include "servo_ctrl.h"
#include "config.h"
#include <ESP32Servo.h>

namespace {
enum class MotionPhase {
  IDLE,
  PRESSING,
  RETURNING,
  PREVIEWING,
};

Servo gServo;
SwitchConfig gCfg = {
    DEFAULT_ON_ANGLE,
    DEFAULT_OFF_ANGLE,
    DEFAULT_MID_ANGLE,
    DEFAULT_PRESS_MS,
};

MotionPhase gPhase = MotionPhase::IDLE;
SwitchState gState = SwitchState::UNKNOWN;
SwitchState gPendingState = SwitchState::UNKNOWN;
unsigned long gPhaseStartMs = 0;

int clampAngle(int angle) {
  if (angle < ANGLE_MIN) return ANGLE_MIN;
  if (angle > ANGLE_MAX) return ANGLE_MAX;
  return angle;
}

void attachAndMove(int angle) {
  if (!gServo.attached()) {
    gServo.setPeriodHertz(SERVO_PWM_HZ);
    gServo.attach(SERVO_PIN, SERVO_MIN_US, SERVO_MAX_US);
  }
  gServo.write(clampAngle(angle));
}

void releaseServo() {
  if (gServo.attached()) {
    gServo.detach();
  }
}
} // namespace

const char* switchStateToStr(SwitchState state) {
  switch (state) {
    case SwitchState::ON:
      return "ON";
    case SwitchState::OFF:
      return "OFF";
    default:
      return "UNKNOWN";
  }
}

void servoInit(const SwitchConfig& cfg) {
  gCfg = clampConfig(cfg);
  ESP32PWM::allocateTimer(0);
  gPhase = MotionPhase::IDLE;
  gState = SwitchState::UNKNOWN;
  gPendingState = SwitchState::UNKNOWN;
}

void servoUpdateConfig(const SwitchConfig& cfg) {
  gCfg = clampConfig(cfg);
}

bool servoTriggerOn() {
  if (gPhase != MotionPhase::IDLE) return false;
  attachAndMove(gCfg.onAngle);
  gPendingState = SwitchState::ON;
  gPhase = MotionPhase::PRESSING;
  gPhaseStartMs = millis();
  return true;
}

bool servoTriggerOff() {
  if (gPhase != MotionPhase::IDLE) return false;
  attachAndMove(gCfg.offAngle);
  gPendingState = SwitchState::OFF;
  gPhase = MotionPhase::PRESSING;
  gPhaseStartMs = millis();
  return true;
}

bool servoTriggerMid() {
  if (gPhase != MotionPhase::IDLE) return false;
  attachAndMove(gCfg.midAngle);
  gPendingState = gState;
  gPhase = MotionPhase::RETURNING;
  gPhaseStartMs = millis();
  return true;
}

bool servoPreviewAngle(int angle) {
  if (gPhase != MotionPhase::IDLE) return false;
  attachAndMove(angle);
  gPhase = MotionPhase::PREVIEWING;
  gPhaseStartMs = millis();
  return true;
}

bool servoIsBusy() {
  return gPhase != MotionPhase::IDLE;
}

SwitchState servoGetState() {
  return gState;
}

bool servoTick() {
  if (gPhase == MotionPhase::IDLE) return false;

  const unsigned long elapsed = millis() - gPhaseStartMs;

  if (gPhase == MotionPhase::PRESSING) {
    if (elapsed >= static_cast<unsigned long>(gCfg.pressMs)) {
      attachAndMove(gCfg.midAngle);
      gPhase = MotionPhase::RETURNING;
      gPhaseStartMs = millis();
    }
    return false;
  }

  if (gPhase == MotionPhase::RETURNING) {
    if (elapsed >= RETURN_SETTLE_MS) {
      releaseServo();
      gState = gPendingState;
      gPhase = MotionPhase::IDLE;
      return true;
    }
    return false;
  }

  if (gPhase == MotionPhase::PREVIEWING) {
    if (elapsed >= PREVIEW_HOLD_MS) {
      releaseServo();
      gPhase = MotionPhase::IDLE;
      return true;
    }
    return false;
  }

  return false;
}
