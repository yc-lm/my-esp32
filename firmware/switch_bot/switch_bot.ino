#include "ble_service.h"
#include "config.h"
#include "servo_ctrl.h"
#include "storage.h"

namespace {
SwitchConfig gConfig;
String gSerialLine;
unsigned long gLastLedToggleMs = 0;
bool gLedOn = false;

void setLed(bool on) {
  gLedOn = on;
  const int level = LED_ACTIVE_LOW ? (on ? LOW : HIGH) : (on ? HIGH : LOW);
  digitalWrite(LED_PIN, level);
}

// 指示灯状态：动作中快闪，已连接常亮，未连接慢闪
void updateStatusLed() {
  const unsigned long now = millis();
  if (servoIsBusy()) {
    if (now - gLastLedToggleMs >= 120) {
      gLastLedToggleMs = now;
      setLed(!gLedOn);
    }
    return;
  }
  if (bleIsConnected()) {
    if (!gLedOn) setLed(true);
    return;
  }
  if (now - gLastLedToggleMs >= 1000) {
    gLastLedToggleMs = now;
    setLed(!gLedOn);
  }
}

void printHelp() {
  Serial.println("=== 串口调试指令 ===");
  Serial.println("  on                     : 执行开灯动作");
  Serial.println("  off                    : 执行关灯动作");
  Serial.println("  mid                    : 回到中位");
  Serial.println("  move <angle>           : 试转到指定角度 (10~170)");
  Serial.println("  cfg                    : 打印当前配置 JSON");
  Serial.println("  state                  : 打印当前状态 JSON");
  Serial.println("  set <on> <off> <mid> <ms> : 修改并保存配置到 Flash");
  Serial.println("  pin                    : 查看当前 6 位蓝牙密码");
  Serial.println("  resetpin               : 重置蓝牙密码为出厂默认值");
  Serial.println("  help                   : 显示帮助");
}

void handleSerialCommand(String line) {
  line.trim();
  if (line.length() == 0) return;

  String lower = line;
  lower.toLowerCase();

  if (lower == "on") {
    if (servoTriggerOn()) {
      bleNotifyState(servoGetState(), servoIsBusy());
      Serial.println("[CMD] 执行开灯动作");
    } else {
      Serial.println("[CMD] 舵机正忙");
    }
  } else if (lower == "off") {
    if (servoTriggerOff()) {
      bleNotifyState(servoGetState(), servoIsBusy());
      Serial.println("[CMD] 执行关灯动作");
    } else {
      Serial.println("[CMD] 舵机正忙");
    }
  } else if (lower == "mid") {
    if (servoTriggerMid()) {
      bleNotifyState(servoGetState(), servoIsBusy());
      Serial.println("[CMD] 回到中位");
    } else {
      Serial.println("[CMD] 舵机正忙");
    }
  } else if (lower.startsWith("move ")) {
    int angle = lower.substring(5).toInt();
    if (servoPreviewAngle(angle)) {
      bleNotifyState(servoGetState(), servoIsBusy());
      Serial.print("[CMD] 试转到角度: ");
      Serial.println(angle);
    } else {
      Serial.println("[CMD] 舵机正忙");
    }
  } else if (lower == "cfg") {
    gConfig = storageLoad();
    Serial.println(configToJson(gConfig));
  } else if (lower == "state") {
    Serial.println(stateToJson(servoGetState(), servoIsBusy(), bleIsAuthenticated(), ""));
  } else if (lower == "pin") {
    Serial.print("[PIN] ");
    Serial.println(storageLoadPin());
  } else if (lower == "resetpin") {
    String p = storageResetPin();
    bleSyncPin(p);
    Serial.print("[PIN] 已重置为: ");
    Serial.println(p);
  } else if (lower.startsWith("set ")) {
    int onA = 0, offA = 0, midA = 0, ms = 0;
    if (sscanf(lower.c_str() + 4, "%d %d %d %d", &onA, &offA, &midA, &ms) == 4) {
      SwitchConfig raw = {onA, offA, midA, ms};
      gConfig = storageSave(raw);
      servoUpdateConfig(gConfig);
      bleSyncConfigValue(gConfig);
      Serial.print("[CMD] 已保存: ");
      Serial.println(configToJson(gConfig));
    } else {
      Serial.println("[CMD] 参数格式错误，用法: set <on> <off> <mid> <ms>");
    }
  } else if (lower == "help") {
    printHelp();
  } else {
    Serial.println("[CMD] 未知指令，输入 help 查看用法");
  }
}

void pollSerial() {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (gSerialLine.length() > 0) {
        handleSerialCommand(gSerialLine);
        gSerialLine = "";
      }
    } else if (gSerialLine.length() < 96) {
      gSerialLine += c;
    }
  }
}
} // namespace

void setup() {
  pinMode(LED_PIN, OUTPUT);
  setLed(false);

  Serial.begin(SERIAL_BAUD);
  delay(500);

  storageInit();
  gConfig = storageLoad();
  String pin = storageLoadPin();
  servoInit(gConfig);
  bleInit(gConfig, pin);

  Serial.println();
  Serial.println("========================================");
  Serial.println("  ESP32-C3 蓝牙开关控制器已启动");
  Serial.print("  当前配置: ");
  Serial.println(configToJson(gConfig));
  Serial.println("========================================");
  printHelp();
}

void loop() {
  if (servoTick()) {
    bleNotifyState(servoGetState(), servoIsBusy());
    Serial.print("[STATE] ");
    Serial.println(stateToJson(servoGetState(), servoIsBusy(), bleIsAuthenticated(), ""));
  }
  bleTick();
  updateStatusLed();
  pollSerial();
}
