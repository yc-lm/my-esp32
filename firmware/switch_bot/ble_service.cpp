#include "ble_service.h"
#include "config.h"

#include <BLE.h>

namespace {
BLEServer gServer;
BLECharacteristic gCmdChar;
BLECharacteristic gCfgChar;
BLECharacteristic gStateChar;

SwitchConfig gCachedCfg = {
    DEFAULT_ON_ANGLE,
    DEFAULT_OFF_ANGLE,
    DEFAULT_MID_ANGLE,
    DEFAULT_PRESS_MS,
};

String gPin = DEFAULT_PIN;
bool gConnected = false;
bool gAuthenticated = false;
int gFailedAttempts = 0;
unsigned long gLockUntilMs = 0;
String gLastErr = "";

bool gNeedRestartAdv = false;
bool gPendingStateNotify = false;
unsigned long gDisconnectMs = 0;

bool isLockedNow() {
  if (gLockUntilMs == 0) return false;
  if (static_cast<long>(millis() - gLockUntilMs) >= 0) {
    gLockUntilMs = 0;
    gFailedAttempts = 0;
    return false;
  }
  return true;
}

void triggerStateNotify(const char* errCode) {
  gLastErr = errCode ? errCode : "";
  gPendingStateNotify = true;
}

void handleCmdWrite(BLECharacteristic c, const BLEConnInfo& conn) {
  (void)conn;
  String raw = c.getStringValue();
  raw.trim();
  if (raw.length() == 0) return;

  String upper = raw;
  upper.toUpperCase();

  // 鉴权指令：AUTH:<6位PIN>
  if (upper.startsWith("AUTH:")) {
    if (isLockedNow()) {
      Serial.println("[BLE] 鉴权尝试过多，处于锁定状态");
      triggerStateNotify("LOCKED");
      return;
    }
    String inputPin = raw.substring(5);
    inputPin.trim();
    if (inputPin == gPin) {
      gAuthenticated = true;
      gFailedAttempts = 0;
      gLockUntilMs = 0;
      Serial.println("[BLE] PIN 鉴权通过");
      triggerStateNotify("");
    } else {
      gAuthenticated = false;
      gFailedAttempts++;
      if (gFailedAttempts >= AUTH_MAX_FAILS) {
        gLockUntilMs = millis() + AUTH_LOCK_MS;
        Serial.println("[BLE] PIN 连续错误，已锁定 10 秒");
        triggerStateNotify("LOCKED");
      } else {
        Serial.println("[BLE] PIN 错误");
        triggerStateNotify("BAD_PIN");
      }
    }
    return;
  }

  // 未通过鉴权时拒绝一切控制与改密指令
  if (!gAuthenticated) {
    Serial.println("[BLE] 未鉴权连接，拒绝执行指令");
    triggerStateNotify("AUTH_REQUIRED");
    return;
  }

  // 修改密码指令：SETPIN:<新6位数字>
  if (upper.startsWith("SETPIN:")) {
    String nextPin = raw.substring(7);
    nextPin.trim();
    if (storageSavePin(nextPin)) {
      gPin = nextPin;
      Serial.println("[BLE] 已更新 6 位 PIN 密码");
      triggerStateNotify("PIN_UPDATED");
    } else {
      Serial.println("[BLE] 新 PIN 格式非法（须为 6 位数字）");
      triggerStateNotify("BAD_PIN_FORMAT");
    }
    return;
  }

  Serial.print("[BLE] 收到指令: ");
  Serial.println(upper);

  bool started = false;
  if (upper == "ON") {
    started = servoTriggerOn();
  } else if (upper == "OFF") {
    started = servoTriggerOff();
  } else if (upper == "MID") {
    started = servoTriggerMid();
  } else if (upper.startsWith("MOVE:")) {
    int angle = upper.substring(5).toInt();
    started = servoPreviewAngle(angle);
  } else {
    Serial.println("[BLE] 忽略未知指令");
    return;
  }

  if (started) {
    triggerStateNotify("");
  } else {
    Serial.println("[BLE] 舵机正忙，已忽略重复指令");
  }
}

void handleCfgWrite(BLECharacteristic c, const BLEConnInfo& conn) {
  (void)conn;
  if (!gAuthenticated) {
    Serial.println("[BLE] 未鉴权连接，拒绝修改配置");
    bleSyncConfigValue(gCachedCfg);
    triggerStateNotify("AUTH_REQUIRED");
    return;
  }

  String payload = c.getStringValue();
  payload.trim();
  Serial.print("[BLE] 收到配置更新: ");
  Serial.println(payload);

  SwitchConfig nextCfg;
  if (!parseConfigJson(payload, gCachedCfg, nextCfg)) {
    Serial.println("[BLE] 配置 JSON 无效，保持原配置不变");
    bleSyncConfigValue(gCachedCfg);
    return;
  }

  gCachedCfg = storageSave(nextCfg);
  servoUpdateConfig(gCachedCfg);
  bleSyncConfigValue(gCachedCfg);
  Serial.print("[BLE] 配置已保存: ");
  Serial.println(configToJson(gCachedCfg));
}
} // namespace

String stateToJson(SwitchState state, bool busy, bool authed, const char* errCode) {
  String json = "{";
  json += "\"state\":\"" + String(switchStateToStr(state)) + "\",";
  json += "\"busy\":" + String(busy ? "true" : "false") + ",";
  json += "\"auth\":" + String(authed ? "true" : "false") + ",";
  json += "\"err\":\"" + String(errCode ? errCode : "") + "\"";
  json += "}";
  return json;
}

void bleInit(const SwitchConfig& cfg, const String& pin) {
  gCachedCfg = clampConfig(cfg);
  gPin = isValidPin(pin) ? pin : String(DEFAULT_PIN);
  gAuthenticated = false;
  gLastErr = "";

  BTStatus initStatus = BLE.begin(BLE_DEVICE_NAME);
  if (!initStatus) {
    Serial.printf("[BLE] 初始化失败: %s\n", initStatus.toString());
    return;
  }

  gServer = BLE.createServer();
  if (!gServer) {
    Serial.println("[BLE] 创建 Server 失败");
    return;
  }

  gServer.onConnect([](BLEServer s, const BLEConnInfo& conn) {
    (void)s;
    gConnected = true;
    gAuthenticated = false;
    gLastErr = "";
    gNeedRestartAdv = false;
    Serial.printf("[BLE] 手机已连接: %s（等待 PIN 鉴权）\n", conn.getAddress().toString().c_str());
  });

  gServer.onDisconnect([](BLEServer s, const BLEConnInfo& conn, uint8_t reason) {
    (void)s;
    (void)conn;
    gConnected = false;
    gAuthenticated = false;
    gLastErr = "";
    gNeedRestartAdv = true;
    gDisconnectMs = millis();
    Serial.printf("[BLE] 手机已断开 (reason=0x%02X)，准备恢复广播\n", reason);
  });

  const BLEUUID svcUuid(BLE_SERVICE_UUID);
  BLEService svc = gServer.createService(svcUuid);
  if (!svc) {
    Serial.println("[BLE] 创建 Service 失败");
    return;
  }

  gCmdChar = svc.createCharacteristic(
      BLEUUID(BLE_CHAR_CMD_UUID),
      BLEProperty::Write | BLEProperty::WriteNR,
      BLEPermission::WriteOpen);
  if (gCmdChar) {
    gCmdChar.onWrite(handleCmdWrite);
  } else {
    Serial.println("[BLE] 创建 Command 特征失败");
  }

  gCfgChar = svc.createCharacteristic(
      BLEUUID(BLE_CHAR_CFG_UUID),
      BLEProperty::Read | BLEProperty::Write,
      BLEPermission::ReadWriteOpen);
  if (gCfgChar) {
    gCfgChar.onWrite(handleCfgWrite);
    gCfgChar.setValue(configToJson(gCachedCfg));
  } else {
    Serial.println("[BLE] 创建 Config 特征失败");
  }

  gStateChar = svc.createCharacteristic(
      BLEUUID(BLE_CHAR_STATE_UUID),
      BLEProperty::Read | BLEProperty::Notify,
      BLEPermission::ReadOpen);
  if (gStateChar) {
    gStateChar.setValue(stateToJson(servoGetState(), servoIsBusy(), gAuthenticated, ""));
  } else {
    Serial.println("[BLE] 创建 State 特征失败");
  }

  BTStatus startStatus = gServer.start();
  if (!startStatus) {
    Serial.printf("[BLE] 启动 Server 失败: %s\n", startStatus.toString());
    return;
  }

  BLEAdvertising adv = BLE.getAdvertising();
  adv.addServiceUUID(svcUuid);
  BTStatus advStatus = adv.start();
  if (!advStatus) {
    Serial.printf("[BLE] 启动广播失败: %s\n", advStatus.toString());
    return;
  }

  Serial.print("[BLE] 已开始广播，设备名: ");
  Serial.println(BLE_DEVICE_NAME);
}

void bleNotifyState(SwitchState state, bool busy) {
  if (!gStateChar) return;
  String payload = stateToJson(state, busy, gAuthenticated, gLastErr.c_str());
  gStateChar.setValue(payload);
  if (gConnected && gStateChar.getSubscribedCount() > 0) {
    gStateChar.notify();
  }
}

void bleSyncConfigValue(const SwitchConfig& cfg) {
  gCachedCfg = clampConfig(cfg);
  if (!gCfgChar) return;
  gCfgChar.setValue(configToJson(gCachedCfg));
}

void bleSyncPin(const String& pin) {
  if (isValidPin(pin)) {
    gPin = pin;
  }
}

bool bleIsConnected() {
  return gConnected;
}

bool bleIsAuthenticated() {
  return gAuthenticated;
}

void bleTick() {
  if (gPendingStateNotify) {
    gPendingStateNotify = false;
    bleNotifyState(servoGetState(), servoIsBusy());
    gLastErr = "";
  }

  if (gNeedRestartAdv && (millis() - gDisconnectMs >= 200)) {
    gNeedRestartAdv = false;
    BLE.startAdvertising();
    Serial.println("[BLE] 已恢复广播");
  }
}
