#include "storage.h"
#include "config.h"
#include <Preferences.h>

namespace {
Preferences prefs;

int clampInt(int value, int minVal, int maxVal) {
  if (value < minVal) return minVal;
  if (value > maxVal) return maxVal;
  return value;
}

// 从简单扁平 JSON 字符串中提取指定键对应的整数值
bool extractJsonInt(const String& json, const char* key, int& outVal) {
  String pattern = String("\"") + key + "\"";
  int keyIdx = json.indexOf(pattern);
  if (keyIdx < 0) return false;

  int colonIdx = json.indexOf(':', keyIdx + pattern.length());
  if (colonIdx < 0) return false;

  int i = colonIdx + 1;
  const int len = json.length();
  while (i < len && (json[i] == ' ' || json[i] == '\t' || json[i] == '\r' || json[i] == '\n')) {
    i++;
  }
  if (i >= len) return false;

  bool negative = false;
  if (json[i] == '-') {
    negative = true;
    i++;
  }
  if (i >= len || !isDigit(json[i])) return false;

  long val = 0;
  while (i < len && isDigit(json[i])) {
    val = val * 10 + (json[i] - '0');
    if (val > 100000) val = 100000; // 防止极端大数溢出
    i++;
  }
  outVal = static_cast<int>(negative ? -val : val);
  return true;
}
} // namespace

SwitchConfig clampConfig(const SwitchConfig& raw) {
  SwitchConfig safe;
  safe.onAngle = clampInt(raw.onAngle, ANGLE_MIN, ANGLE_MAX);
  safe.offAngle = clampInt(raw.offAngle, ANGLE_MIN, ANGLE_MAX);
  safe.midAngle = clampInt(raw.midAngle, ANGLE_MIN, ANGLE_MAX);
  safe.pressMs = clampInt(raw.pressMs, PRESS_MS_MIN, PRESS_MS_MAX);
  return safe;
}

void storageInit() {
  // Preferences 在每次读写时按需打开，这里保留初始化入口以便扩展
}

SwitchConfig storageLoad() {
  SwitchConfig cfg = {
      DEFAULT_ON_ANGLE,
      DEFAULT_OFF_ANGLE,
      DEFAULT_MID_ANGLE,
      DEFAULT_PRESS_MS,
  };
  if (prefs.begin(NVS_NAMESPACE, true)) {
    cfg.onAngle = prefs.getInt("on", DEFAULT_ON_ANGLE);
    cfg.offAngle = prefs.getInt("off", DEFAULT_OFF_ANGLE);
    cfg.midAngle = prefs.getInt("mid", DEFAULT_MID_ANGLE);
    cfg.pressMs = prefs.getInt("ms", DEFAULT_PRESS_MS);
    prefs.end();
  }
  return clampConfig(cfg);
}

SwitchConfig storageSave(const SwitchConfig& cfg) {
  SwitchConfig safe = clampConfig(cfg);
  if (prefs.begin(NVS_NAMESPACE, false)) {
    prefs.putInt("on", safe.onAngle);
    prefs.putInt("off", safe.offAngle);
    prefs.putInt("mid", safe.midAngle);
    prefs.putInt("ms", safe.pressMs);
    prefs.end();
  }
  return safe;
}

String configToJson(const SwitchConfig& cfg) {
  SwitchConfig safe = clampConfig(cfg);
  String json = "{";
  json += "\"on\":" + String(safe.onAngle) + ",";
  json += "\"off\":" + String(safe.offAngle) + ",";
  json += "\"mid\":" + String(safe.midAngle) + ",";
  json += "\"ms\":" + String(safe.pressMs);
  json += "}";
  return json;
}

bool parseConfigJson(const String& json, const SwitchConfig& fallback, SwitchConfig& out) {
  if (json.length() == 0) return false;

  SwitchConfig parsed = fallback;
  int parsedFields = 0;
  int tmp = 0;

  if (extractJsonInt(json, "on", tmp)) {
    parsed.onAngle = tmp;
    parsedFields++;
  }
  if (extractJsonInt(json, "off", tmp)) {
    parsed.offAngle = tmp;
    parsedFields++;
  }
  if (extractJsonInt(json, "mid", tmp)) {
    parsed.midAngle = tmp;
    parsedFields++;
  }
  if (extractJsonInt(json, "ms", tmp)) {
    parsed.pressMs = tmp;
    parsedFields++;
  }

  if (parsedFields == 0) return false;

  out = clampConfig(parsed);
  return true;
}

bool isValidPin(const String& pin) {
  if (pin.length() != PIN_LENGTH) return false;
  for (int i = 0; i < PIN_LENGTH; i++) {
    if (!isDigit(pin[i])) return false;
  }
  return true;
}

String storageLoadPin() {
  String pin = DEFAULT_PIN;
  if (prefs.begin(NVS_NAMESPACE, true)) {
    pin = prefs.getString("pin", DEFAULT_PIN);
    prefs.end();
  }
  if (!isValidPin(pin)) {
    return String(DEFAULT_PIN);
  }
  return pin;
}

bool storageSavePin(const String& pin) {
  if (!isValidPin(pin)) return false;
  if (prefs.begin(NVS_NAMESPACE, false)) {
    prefs.putString("pin", pin);
    prefs.end();
    return true;
  }
  return false;
}

String storageResetPin() {
  storageSavePin(String(DEFAULT_PIN));
  return String(DEFAULT_PIN);
}
