#pragma once

#include <Arduino.h>

// 开关舵机配置结构体
struct SwitchConfig {
  int onAngle;
  int offAngle;
  int midAngle;
  int pressMs;
};

// 对配置参数执行安全范围限幅
SwitchConfig clampConfig(const SwitchConfig& raw);

// 初始化 NVS 存储
void storageInit();

// 从 NVS 加载配置（无记录时返回默认值，且经过安全限幅）
SwitchConfig storageLoad();

// 保存配置到 NVS（保存前自动限幅）
SwitchConfig storageSave(const SwitchConfig& cfg);

// 将配置序列化为标准 JSON 字符串
String configToJson(const SwitchConfig& cfg);

// 解析配置 JSON；若包含至少一个合法字段则更新 out 并返回 true，否则返回 false
bool parseConfigJson(const String& json, const SwitchConfig& fallback, SwitchConfig& out);

// 校验 6 位纯数字 PIN 码格式
bool isValidPin(const String& pin);

// 从 NVS 加载 6 位 PIN 码（无记录时返回 DEFAULT_PIN）
String storageLoadPin();

// 保存 6 位 PIN 码到 NVS（格式非法返回 false）
bool storageSavePin(const String& pin);

// 将 PIN 码重置为 DEFAULT_PIN
String storageResetPin();
