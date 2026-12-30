# ESP32-C3 + MG90S 蓝牙开关固件实施计划（阶段 1）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为已接好线的 ESP32-C3 SuperMini（`COM5`）与 MG90S 舵机搭建 `arduino-cli` 开发环境、编写模块化蓝牙开关固件并烧录实测，实现串口调试、NVS 掉电保存和标准 BLE GATT 控制。

**Architecture:** 固件放在 `firmware/switch_bot/`，拆分为 5 个职责单一的模块：`config.h`（引脚/UUID/默认参数与限幅常量）、`storage`（NVS 掉电持久化与 JSON 解析/序列化）、`servo_ctrl`（非阻塞状态机驱动 MG90S 并在归中位后自动 `detach()` 切断 PWM）、`ble_service`（标准 GATT 服务与断连自动重广播）、`switch_bot.ino`（主循环、LED 状态指示与 USB 串口调试命令）。

**Tech Stack:** `arduino-cli`、`esp32:esp32:esp32c3`（Arduino-ESP32 Core，内置 `BLEDevice` + `Preferences`）、`ESP32Servo`、Python（用于串口自动收发测试与协议校验）。

**Spec:** [2026-12-30-ble-light-switch-design.md](file:///d:/my-esp32-mini/docs/superpowers/specs/2026-12-30-ble-light-switch-design.md)

## Global Constraints

- 硬件引脚固定：`SERVO_PIN = 4`（GPIO4），板载蓝灯 `LED_PIN = 8`（低电平点亮）。
- 角度硬限幅 `10° ~ 170°`，按压时长硬限幅 `150 ~ 1500 ms`；默认 `on=125`、`off=55`、`mid=90`、`ms=400`。
- BLE 广播名固定为 `LightSwitch-C3`；Service UUID 为 `4fafc201-1fb5-459e-8fcc-c5c9c331914b`；Command / Config / State 特征 UUID 与设计文档逐字一致。
- 每次舵机动作回到中位并等待 `300 ms` 到位后必须调用 `detach()` 释放 PWM，防止待机嗡嗡响或发热。
- 所有代码注释使用中文；提交信息遵循 Conventional Commits（`<type>(<scope>): <中文描述>`）。

## Review Focus

- 写入越界角度（如 `0`、`180`、`-10`、`999`）或越界时长（如 `10`、`9999`）时，必须被夹紧到 `[10, 170]` 和 `[150, 1500]`，绝不输出超限脉宽导致舵机堵转。
- 写入残缺或非 JSON 的 Config 载荷（如 `""`、`"bad"`、`{"on":120}`）时，不能覆盖破坏已保存的有效配置，应保留原值或回退到安全默认值。
- 动作执行中（`busy == true`）连续收到 `ON`/`OFF` 指令时，必须忽略重复触发而不打断当前回中位流程。
- 手机断开 BLE 连接后，ESP32-C3 必须立即重启广播，确保下次打开 App 可再次扫描和重连。
- 编译时必须开启 `CDCOnBoot=cdc`，否则 ESP32-C3 原生 USB 串口（`COM5`）无打印且无法接收调试指令。

---

### Task 1: 安装并初始化 `arduino-cli` 与 ESP32-C3 编译烧录环境

**Files:**
- Create: `firmware/README.md`（记录编译/烧录/串口命令，方便后续一键复现）

**Interfaces:**
- Produces: 可用的 `arduino-cli`、`esp32:esp32` 核心包、`ESP32Servo` 第三方库，以及验证 `COM5` 可被 `arduino-cli board list` 识别。

- [ ] **Step 1: 通过 `winget` 安装 `arduino-cli` 并验证版本**

Run:
```powershell
winget install --id ArduinoSA.CLI -e --accept-source-agreements --accept-package-agreements
```
刷新 PATH 后验证：
```powershell
arduino-cli version
```
Expected: 输出 `arduino-cli Version: ...`。

- [ ] **Step 2: 配置 ESP32 开发板源并安装 `esp32:esp32` 核心与 `ESP32Servo` 库**

Run:
```powershell
arduino-cli config init --overwrite
arduino-cli config add board_manager.additional_urls https://espressif.github.io/arduino-esp32/package_esp32_index.json
arduino-cli core update-index
arduino-cli core install esp32:esp32
arduino-cli lib install ESP32Servo
```
Expected: `esp32:esp32` 与 `ESP32Servo` 安装成功，无报错。

- [ ] **Step 3: 确认开发板串口 `COM5` 可识别**

Run:
```powershell
arduino-cli board list
```
Expected: 列表中出现 `COM5`（USB Serial）。

- [ ] **Step 4: 写入 `firmware/README.md` 记录常用编译、烧录与串口调试命令**

写入包含 FQBN `esp32:esp32:esp32c3:CDCOnBoot=cdc`、编译与上传到 `COM5` 命令的简明说明文件。

---

### Task 2: 编写 `config.h` 与 `storage`（NVS 持久化 + JSON 解析与安全限幅）

**Files:**
- Create: `firmware/switch_bot/config.h`
- Create: `firmware/switch_bot/storage.h`
- Create: `firmware/switch_bot/storage.cpp`

**Interfaces:**
- Produces:
  - `struct SwitchConfig { int onAngle; int offAngle; int midAngle; int pressMs; };`
  - `SwitchConfig clampConfig(const SwitchConfig& raw);`
  - `void storageInit();`
  - `SwitchConfig storageLoad();`
  - `void storageSave(const SwitchConfig& cfg);`
  - `String configToJson(const SwitchConfig& cfg);`
  - `bool parseConfigJson(const String& json, const SwitchConfig& fallback, SwitchConfig& out);`

- [ ] **Step 1: 创建 `firmware/switch_bot/config.h`**

定义所有常量（禁止散落硬编码）：
- `SERVO_PIN = 4`、`LED_PIN = 8`、`LED_ACTIVE_LOW = true`
- `SERVO_MIN_US = 500`、`SERVO_MAX_US = 2400`
- `ANGLE_MIN = 10`、`ANGLE_MAX = 170`
- `PRESS_MS_MIN = 150`、`PRESS_MS_MAX = 1500`
- `RETURN_SETTLE_MS = 300`、`PREVIEW_HOLD_MS = 800`
- 默认配置：`DEFAULT_ON_ANGLE = 125`、`DEFAULT_OFF_ANGLE = 55`、`DEFAULT_MID_ANGLE = 90`、`DEFAULT_PRESS_MS = 400`
- BLE 名称与 4 个 UUID 常量（与设计文档逐字一致）。

- [ ] **Step 2: 创建 `firmware/switch_bot/storage.h` 与 `storage.cpp`**

实现：
- `clampConfig()`：把角度夹紧到 `[ANGLE_MIN, ANGLE_MAX]`，按压时长夹紧到 `[PRESS_MS_MIN, PRESS_MS_MAX]`。
- `storageLoad()` / `storageSave()`：使用 `Preferences`（命名空间 `"swbot"`）读写 4 个整型键值，读取时自动调用 `clampConfig()`。
- `configToJson()`：输出严格 JSON `{"on":125,"off":55,"mid":90,"ms":400}`。
- `parseConfigJson()`：解析 `"on"`、`"off"`、`"mid"`、`"ms"` 整数字段；至少解析出 1 个合法字段才返回 `true`，未提供字段继承 `fallback`，结果经 `clampConfig()` 限幅；非法/空输入返回 `false` 且不改动原配置。

---

### Task 3: 编写 `servo_ctrl`（非阻塞舵机状态机 + 自动释放 PWM）

**Files:**
- Create: `firmware/switch_bot/servo_ctrl.h`
- Create: `firmware/switch_bot/servo_ctrl.cpp`

**Interfaces:**
- Consumes: `config.h`、`SwitchConfig`
- Produces:
  - `enum class SwitchState { UNKNOWN, ON, OFF };`
  - `const char* switchStateToStr(SwitchState s);`
  - `void servoInit(const SwitchConfig& cfg);`
  - `void servoUpdateConfig(const SwitchConfig& cfg);`
  - `bool servoTriggerOn();`
  - `bool servoTriggerOff();`
  - `bool servoTriggerMid();`
  - `bool servoPreviewAngle(int angle);`
  - `bool servoIsBusy();`
  - `SwitchState servoGetState();`
  - `bool servoTick();`（返回 `true` 表示状态刚刚发生变化，需要触发 BLE Notify）

- [ ] **Step 1: 创建 `firmware/switch_bot/servo_ctrl.h` 与 `servo_ctrl.cpp`**

实现非阻塞状态机（`IDLE` / `PRESSING` / `RETURNING` / `PREVIEWING`）：
- `servoInit()`：分配 PWM 定时器，但不立即上电乱转（保持 `IDLE`、未 attach，防止插 USB 时舵机突然猛打）。
- `servoTriggerOn()` / `servoTriggerOff()`：若 `busy` 返回 `false`；否则 `attach(SERVO_PIN, SERVO_MIN_US, SERVO_MAX_US)`，写入目标角，进入 `PRESSING`，记录时间戳，触发状态变化。
- `servoTick()`：在 `loop()` 中高频调用：
  - `PRESSING` 满 `pressMs` → 写入 `midAngle` → 进入 `RETURNING`；
  - `RETURNING` 满 `RETURN_SETTLE_MS`（300ms）→ `detach()` → 更新 `SwitchState`（`ON` 或 `OFF`）→ 进入 `IDLE` 并返回 `true`；
  - `PREVIEWING` 满 `PREVIEW_HOLD_MS`（800ms）→ `detach()` → 进入 `IDLE` 并返回 `true`。

---

### Task 4: 编写 `ble_service` 与主入口 `switch_bot.ino`（BLE GATT + 串口调试）

**Files:**
- Create: `firmware/switch_bot/ble_service.h`
- Create: `firmware/switch_bot/ble_service.cpp`
- Create: `firmware/switch_bot/switch_bot.ino`

**Interfaces:**
- Consumes: `config.h`、`storage.h`、`servo_ctrl.h`
- Produces:
  - `void bleInit(const SwitchConfig& cfg);`
  - `void bleNotifyState(SwitchState state, bool busy);`
  - `void bleSyncConfigValue(const SwitchConfig& cfg);`
  - `bool bleIsConnected();`
  - `void bleTick();`（处理断连后延迟 200ms 自动恢复广播，避免在回调中直接阻塞）

- [ ] **Step 1: 创建 `firmware/switch_bot/ble_service.h` 与 `ble_service.cpp`**

实现基于内置 `BLEDevice.h` 的 GATT 服务：
- `BLEDevice::init(BLE_DEVICE_NAME)` 创建 Service `BLE_SERVICE_UUID`。
- `Command` 特征回调：`ON` → `servoTriggerOn()`、`OFF` → `servoTriggerOff()`、`MID` → `servoTriggerMid()`、`MOVE:<angle>` → `servoPreviewAngle(angle)`（注意兼容 `String(pChar->getValue().c_str())` 写法，同时在触发时通知 State）。
- `Config` 特征回调：读返回 `configToJson()`；写调用 `parseConfigJson()`，有效则 `storageSave()` + `servoUpdateConfig()` + 更新特征值。
- `State` 特征：挂 `BLE2902` 描述符支持 Notify，格式 `{"state":"ON","busy":false}`。
- `BLEServerCallbacks`：记录连接状态；断连时置标记，在 `bleTick()` 中自动调用 `BLEDevice::startAdvertising()`。

- [ ] **Step 2: 创建 `firmware/switch_bot/switch_bot.ino`**

实现：
- `setup()`：初始化 USB 串口（115200）、板载蓝灯 `GPIO8`、`storageInit()` 读取配置、`servoInit()`、`bleInit()`，打印启动横幅和当前配置。
- `loop()`：调用 `servoTick()`（状态变化时 `bleNotifyState()`）、`bleTick()`、LED 状态刷新（待连接慢闪 / 已连接常亮 / 动作中快闪）、以及非阻塞串口命令行解析（支持 `on`、`off`、`mid`、`move <angle>`、`cfg`、`set <on> <off> <mid> <ms>`、`help`）。

---

### Task 5: 编译、烧录至 `COM5` 并实机验证

**Files:**
- Verify: `firmware/switch_bot/`

- [ ] **Step 1: 编译固件**

Run:
```powershell
arduino-cli compile --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc d:\my-esp32-mini\firmware\switch_bot
```
Expected: 编译通过，无报错。

- [ ] **Step 2: 烧录到 `COM5`**

Run:
```powershell
arduino-cli upload -p COM5 --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc d:\my-esp32-mini\firmware\switch_bot
```
Expected: `Hash of data verified. Leaving... Hard resetting via RTS pin...`。

- [ ] **Step 3: 串口实机验证（舵机动作 + 越界限幅 + NVS 掉电保持）**

使用 Python `pyserial`（或内置串口脚本）打开 `COM5`（115200）：
1. 发送 `cfg`，验证输出默认 JSON `{"on":125,"off":55,"mid":90,"ms":400}`；
2. 发送 `on`、`off`、`mid`，观察 MG90S 平稳转动并在回中位后自动停止无嗡嗡声；
3. 发送 `set 200 -5 90 9999`，验证被安全限幅为 `{"on":170,"off":10,"mid":90,"ms":1500}`；
4. 恢复默认 `set 125 55 90 400` 并确认手机系统蓝牙扫描能看到 `LightSwitch-C3`。
