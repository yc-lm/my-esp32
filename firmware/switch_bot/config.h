#pragma once

#include <Arduino.h>

// ================= 硬件引脚定义 =================
constexpr int SERVO_PIN = 4;          // MG90S PWM 信号脚 (GPIO4)
constexpr int LED_PIN = 8;            // ESP32-C3 SuperMini 板载蓝灯 (GPIO8)
constexpr bool LED_ACTIVE_LOW = true; // 板载蓝灯低电平点亮

// ================= 舵机脉宽与安全限幅 =================
constexpr int SERVO_PWM_HZ = 50;      // 标准 50Hz 舵机频率
constexpr int SERVO_MIN_US = 500;     // MG90S 0° 脉宽 (us)
constexpr int SERVO_MAX_US = 2400;    // MG90S 180° 脉宽 (us)

constexpr int ANGLE_MIN = 10;         // 软件最小安全角度，防止撞死机械限位
constexpr int ANGLE_MAX = 170;        // 软件最大安全角度，防止撞死机械限位

constexpr int PRESS_MS_MIN = 150;     // 按压保持最小时长 (ms)
constexpr int PRESS_MS_MAX = 1500;    // 按压保持最大时长 (ms)

constexpr unsigned long RETURN_SETTLE_MS = 300; // 回到中位后等待到位再释放 PWM 的时长 (ms)
constexpr unsigned long PREVIEW_HOLD_MS = 800;  // 校准试转保持时长 (ms)

// ================= 默认舵机动作参数 =================
constexpr int DEFAULT_ON_ANGLE = 125;  // 默认开灯角度
constexpr int DEFAULT_OFF_ANGLE = 55;  // 默认关灯角度
constexpr int DEFAULT_MID_ANGLE = 90;  // 默认中位角度
constexpr int DEFAULT_PRESS_MS = 400;  // 默认按压保持时长 (ms)

// ================= BLE GATT 协议常量 =================
constexpr const char* BLE_DEVICE_NAME = "LightSwitch-C3";
constexpr const char* BLE_SERVICE_UUID = "4fafc201-1fb5-459e-8fcc-c5c9c331914b";
constexpr const char* BLE_CHAR_CMD_UUID = "beb5483e-36e1-4688-b7f5-ea07361b26a8";
constexpr const char* BLE_CHAR_CFG_UUID = "beb5483e-36e1-4688-b7f5-ea07361b26a9";
constexpr const char* BLE_CHAR_STATE_UUID = "beb5483e-36e1-4688-b7f5-ea07361b26aa";

// ================= 串口与 NVS 配置 =================
constexpr unsigned long SERIAL_BAUD = 115200;
constexpr const char* NVS_NAMESPACE = "swbot";

// ================= BLE 6 位 PIN 密码鉴权 =================
constexpr const char* DEFAULT_PIN = "210306";
constexpr int PIN_LENGTH = 6;
constexpr int AUTH_MAX_FAILS = 5;
constexpr unsigned long AUTH_LOCK_MS = 10000;
