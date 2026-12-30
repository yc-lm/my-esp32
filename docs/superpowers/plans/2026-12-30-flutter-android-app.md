# Flutter Android 蓝牙开关控制 App 实施计划（阶段 2）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 搭建轻量化 Flutter + Android 命令行编译环境（免装 Android Studio），开发与 ESP32-C3 固件配套的跨平台控制 App（含主控页与实时角度校准页），通过单元测试与静态分析，最终打包输出可直接安装的 Android `.apk`。

**Architecture:** 工程位于 `d:\my-esp32-mini\app`，按清晰职责分层：`constants/ble_constants.dart`（与固件逐字一致的 UUID 与限幅常量）、`models/switch_config.dart`（纯 Dart 数据模型与 JSON 编解码/限幅）、`ble/switch_ble_client.dart`（封装 `flutter_blue_plus` 扫描、记忆重连、指令发送与 Notify 状态流）、`pages/home_page.dart`（连接状态栏 + 大号开关按钮）、`pages/calibrate_page.dart`（滑块实时试转与保存配置）。保留标准 `ios/` 目录以便后续在 macOS 上直接出 iOS 包。

**Tech Stack:** Flutter (stable)、Dart、OpenJDK 17、Android Command Line Tools（API 35）、`flutter_blue_plus`、`permission_handler`、`shared_preferences`。

**Spec:** [2026-12-30-ble-light-switch-design.md](file:///d:/my-esp32-mini/docs/superpowers/specs/2026-12-30-ble-light-switch-design.md)

## Global Constraints

- BLE 广播名与 UUID 与固件 `config.h` 逐字一致：
  - 设备名：`LightSwitch-C3`
  - Service：`4fafc201-1fb5-459e-8fcc-c5c9c331914b`
  - Command：`beb5483e-36e1-4688-b7f5-ea07361b26a8`
  - Config：`beb5483e-36e1-4688-b7f5-ea07361b26a9`
  - State：`beb5483e-36e1-4688-b7f5-ea07361b26aa`
- 角度范围 `10° ~ 170°`，按压时长 `150 ~ 1500 ms`；默认 `on=125`、`off=55`、`mid=90`、`ms=400`。
- 兼容 Android 12+（`BLUETOOTH_SCAN` / `BLUETOOTH_CONNECT`）与 Android 11 及以下定位蓝牙权限；`minSdk >= 21`。
- 所有代码注释使用中文；业务常量集中定义，不散落硬编码。

## Review Focus

- 手机未打开系统蓝牙或拒绝蓝牙权限时，App 必须给出清晰提示与引导，绝不抛出未捕获异常闪退。
- 固件返回残缺/非 JSON 的 Config 或 State 字节流时，模型解析层必须安全回退默认值而不崩溃。
- 舵机执行动作期间（`busy == true`）用户连点开/关按钮时，界面必须置灰禁用并显示进度，避免重复下发指令。
- 蓝牙意外断开（如 ESP32 断电重启或走远）时，连接状态与按钮必须立刻回到“未连接”态，支持一键重连。
- 在中国大陆网络环境下，Pub、Flutter Storage 与 Gradle 必须配置国内镜像，确保依赖拉取与 APK 编译稳定不超时。

---

### Task 1: 安装轻量化 Flutter + OpenJDK 17 + Android 命令行编译工具

**Files:**
- Environment: `C:\flutter`、`C:\Android`、OpenJDK 17

**Interfaces:**
- Produces: 可用的 `flutter`、`java`（JDK 17）、`sdkmanager`，`flutter doctor` 识别 Android toolchain 通过。

- [ ] **Step 1: 通过 `winget` 安装 OpenJDK 17**

Run:
```powershell
winget install --id Microsoft.OpenJDK.17 -e --accept-source-agreements --accept-package-agreements
```

- [ ] **Step 2: 配置国内 Flutter 环境变量并下载安装 Flutter stable SDK 到 `C:\flutter`**

设置用户环境变量：
- `PUB_HOSTED_URL=https://pub.flutter-io.cn`
- `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`
从 `storage.flutter-io.cn` 下载最新 stable Windows zip 并解压到 `C:\flutter`，加入用户 `PATH`。

- [ ] **Step 3: 下载 Android Command Line Tools 到 `C:\Android\cmdline-tools\latest` 并安装编译组件**

使用 `sdkmanager` 接受协议并安装 `platform-tools`、`platforms;android-35`、`build-tools;35.0.0`，设置 `ANDROID_HOME=C:\Android`，运行 `flutter config --android-sdk C:\Android` 与 `flutter doctor`。

---

### Task 2: 创建 `app/` Flutter 工程并配置依赖、Android 权限与国内 Gradle 镜像

**Files:**
- Create: `app/`（通过 `flutter create` 生成）
- Modify: `app/pubspec.yaml`
- Modify: `app/android/app/src/main/AndroidManifest.xml`
- Modify: `app/android/app/build.gradle.kts`（或 `build.gradle`）
- Modify: `app/android/settings.gradle.kts` / `app/android/build.gradle.kts`（添加阿里云镜像加速 Gradle）

**Interfaces:**
- Produces: 可正常 `flutter pub get` 与编译的 Flutter Android/iOS 工程骨架。

- [ ] **Step 1: 初始化 Flutter 工程**

Run:
```powershell
flutter create --org com.myesp32 --project-name light_switch_app d:\my-esp32-mini\app
```

- [ ] **Step 2: 安装 BLE、权限与本地存储依赖**

Run:
```powershell
cd d:\my-esp32-mini\app; flutter pub add flutter_blue_plus permission_handler shared_preferences
```

- [ ] **Step 3: 配置 `AndroidManifest.xml` 权限与 `minSdk = 21`**

写入 Android 12+ (`BLUETOOTH_SCAN` `neverForLocation`、`BLUETOOTH_CONNECT`) 和 Android <= 11 兼容权限，以及 `minSdk = 21`。

---

### Task 3: 编写协议常量与数据模型（TDD）

**Files:**
- Create: `app/lib/constants/ble_constants.dart`
- Create: `app/lib/models/switch_config.dart`
- Create: `app/test/switch_config_test.dart`

**Interfaces:**
- Produces:
  - `BleConstants`（`deviceName`、`serviceUuid`、`cmdCharUuid`、`cfgCharUuid`、`stateCharUuid`、角度与时长上下限常量）
  - `SwitchConfig`（`onAngle`、`offAngle`、`midAngle`、`pressMs`、`clamped()`、`toJsonString()`、`SwitchConfig.fromJsonString(String, {SwitchConfig? fallback})`）
  - `SwitchPowerState` 枚举（`unknown`、`on`、`off`）
  - `SwitchStatus`（`state`、`busy`、`SwitchStatus.fromJsonString(String)`）

- [ ] **Step 1: 编写单元测试 `app/test/switch_config_test.dart`**

测试：
1. `SwitchConfig.clamped()` 将越界值（`200`、`-5`、`9999`）夹紧到 `[10, 170]` 与 `[150, 1500]`；
2. `toJsonString()` / `fromJsonString()` 往返一致；
3. 残缺 JSON 与非法字符串安全回退到 `fallback`（不抛异常）；
4. `SwitchStatus.fromJsonString()` 正确解析 `ON` / `OFF` / `UNKNOWN` 及 `busy` 布尔值，非法输入回退为 `unknown` + `busy: false`。

- [ ] **Step 2: 运行 `flutter test` 确认测试先失败**

- [ ] **Step 3: 实现 `ble_constants.dart` 与 `switch_config.dart`**

- [ ] **Step 4: 再次运行 `flutter test` 确认全部通过**

---

### Task 4: 实现 `SwitchBleClient`（BLE 扫描、连接、自动重连与指令封装）

**Files:**
- Create: `app/lib/ble/switch_ble_client.dart`

**Interfaces:**
- Consumes: `BleConstants`、`SwitchConfig`、`SwitchStatus`
- Produces:
  - `enum BleConnStatus { disconnected, scanning, connecting, connected }`
  - `class SwitchBleClient extends ChangeNotifier`：
    - `BleConnStatus get connStatus`
    - `SwitchStatus get switchStatus`
    - `SwitchConfig get config`
    - `String? get errorMessage`
    - `List<ScanResult> get scanResults`
    - `Future<bool> ensurePermissions()`
    - `Future<void> tryAutoReconnect()`
    - `Future<void> startScan()` / `Future<void> stopScan()`
    - `Future<void> connect(BluetoothDevice device)` / `Future<void> disconnect()`
    - `Future<void> sendOn()` / `sendOff()` / `sendMid()` / `previewAngle(int angle)`
    - `Future<bool> saveConfig(SwitchConfig next)`

- [ ] **Step 1: 实现 `app/lib/ble/switch_ble_client.dart`**

包含：
- 自动申请 Android 蓝牙权限并处理拒绝提示；
- 连接成功后自动发现 `serviceUuid`，绑定 `cmd`/`cfg`/`state` 三个特征，读取当前 `Config` 与 `State`，并开启 `State` Notify 订阅；
- 使用 `SharedPreferences` 记住上次成功连接的 `remoteId`，打开 App 时自动尝试重连；
- 监听连接断开事件，自动重置状态并通知 UI。

---

### Task 5: 实现主控页、角度校准页、静态检查并打包 Android APK

**Files:**
- Create: `app/lib/pages/home_page.dart`
- Create: `app/lib/pages/calibrate_page.dart`
- Modify: `app/lib/main.dart`

**Interfaces:**
- Consumes: `SwitchBleClient`、`SwitchConfig`、`BleConstants`

- [ ] **Step 1: 实现 `home_page.dart`**

包含：
- 顶部连接状态卡片（显示连接状态、设备名、一键扫描/断开/重连按钮、扫描结果底部弹窗）；
- 中间状态提示与大号**开灯** / **关灯**按钮（动作中 `busy == true` 自动禁用并显示转圈）；
- 底部**归中位**按钮与右上角进入**角度校准页**入口。

- [ ] **Step 2: 实现 `calibrate_page.dart` 与 `main.dart`**

包含：
- 4 个滑块（开灯角度 `10~170°`、关灯角度 `10~170°`、中位角度 `10~170°`、按压时长 `150~1500ms`）；
- 每个角度滑块旁配“试转”按钮，点击实时下发 `MOVE:<angle>`；
- 底部“保存到设备”按钮调用 `saveConfig()` 并弹出保存结果 SnackBar。

- [ ] **Step 3: 运行单元测试、静态分析并编译 Android APK**

Run:
```powershell
cd d:\my-esp32-mini\app
flutter test
flutter analyze
flutter build apk --release
```
Expected: 单元测试全部通过、`flutter analyze` 无错误，生成 `d:\my-esp32-mini\app\build\app\outputs\flutter-apk\app-release.apk`。
