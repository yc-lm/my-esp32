# ESP32-C3 + MG90S 蓝牙物理开关控制器设计文档

## 1. 目标与范围

复刻类似“开关机器人”的蓝牙物理按压控制器，用于远程控制罗格朗四位跷板面板最左侧的照明开关。

- **硬件清单（已就绪）**：`ESP32-C3 SuperMini`（USB 串口 `COM5`）、`MG90S` 180° 金属齿轮舵机、400 孔面包板、2.54mm 杜邦线。
- **软件交付**：
  1. `firmware/switch_bot/`：基于 Arduino 框架（`arduino-cli` 编译烧录）的 ESP32-C3 蓝牙舵机控制固件。
  2. `app/`：基于 Flutter（`flutter_blue_plus`）的跨平台手机控制端，优先编译输出 Android `.apk`，保留标准 `ios/` 工程以便后续扩展 iOS。
- **非目标（本期不做）**：云端远程控制、Wi-Fi 配网、锂电池深度休眠管理、多设备群控。

---

## 2. 硬件接线与引脚定义

开发板跨骑插在 400 孔面包板 `c1~c8` 与 `g1~g8`（Type-C 朝上），右侧 `j` 列接 MG90S 舵机三线：

| 功能 | ESP32-C3 SuperMini 引脚 | MG90S 线色 | 面包板坐标 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| 舵机电源正极 | `5V` | 红色（中间） | `j1` | 直接取 USB 5V，禁接 `3V3` |
| 公共地线 | `G`（GND） | 棕色（外侧） | `j2` | 共地 |
| 舵机 PWM 信号 | `4`（GPIO4） | 橙/黄色（外侧） | `j4` | 普通安全 IO，避开 strapping 引脚 |
| 状态指示灯 | `8`（GPIO8，板载蓝灯） | — | 板载 | 低电平点亮：慢闪=待连接，常亮=已连接，快闪=动作中 |

> 供电说明：空载调试直接插电脑原生 USB 3.0 口（`COM5`）；后续上墙带负载长期使用时，改插 5V 手机充电头供电，避免堵转压降导致开发板重启。

---

## 3. 项目目录结构

```text
d:\my-esp32-mini\
├── docs/
│   └── superpowers/
│       └── specs/
│           └── 2026-12-30-ble-light-switch-design.md
├── firmware/
│   └── switch_bot/
│       ├── switch_bot.ino        # 入口：setup / loop 与串口调试命令
│       ├── config.h              # 引脚、UUID、默认角度与限幅常量
│       ├── storage.h / .cpp      # NVS (Preferences) 角度参数持久化
│       ├── servo_ctrl.h / .cpp   # MG90S 非阻塞动作状态机与防堵转保护
│       └── ble_service.h / .cpp  # NimBLE GATT 服务端与状态推送
└── app/                          # Flutter 工程（Android 优先，保留 iOS 结构）
    └── lib/
        ├── main.dart
        ├── models/
        │   └── switch_config.dart
        ├── ble/
        │   └── switch_ble_client.dart
        └── pages/
            ├── home_page.dart        # 连接管理 + 开灯/关灯/归中位主控页
            └── calibrate_page.dart   # 角度与按压时长滑块校准页
```

---

## 4. ESP32-C3 固件设计

### 4.1 依赖库与编译配置
- 开发板平台：`esp32:esp32:esp32c3`（启用 `CDCOnBoot=cdc` 确保 USB Type-C 串口输出正常）
- 第三方库：
  - `ESP32Servo`（PWM 精准驱动 MG90S，脉宽范围 `500us ~ 2400us`）
  - `NimBLE-Arduino`（低内存占用、稳定性高的 BLE 5.0 协议栈）
- 内置库：`Preferences`（NVS 掉电保存）

### 4.2 舵机动作与保护机制（`servo_ctrl`）
- **参数模型**（默认值与合法范围）：
  - `onAngle`：开灯按压角度，默认 `125°`（限幅 `10° ~ 170°`）
  - `offAngle`：关灯按压角度，默认 `55°`（限幅 `10° ~ 170°`）
  - `midAngle`：中位待机角度，默认 `90°`（限幅 `10° ~ 170°`）
  - `pressMs`：按压保持时长，默认 `400 ms`（限幅 `150 ~ 1500 ms`）
- **非阻塞状态机**：
  - `IDLE` → 收到 `ON` / `OFF` → `PRESSING`（`attach(GPIO4)`，转到 `onAngle` 或 `offAngle`，计时 `pressMs`）→ `RETURNING`（转回 `midAngle`，等待 `300 ms` 到位）→ `IDLE`（**调用 `detach()` 切断 PWM**，消除待机嗡嗡声与发热）。
  - 收到 `MID`：`attach` → 转到 `midAngle` → 等待 `300 ms` → `detach()`。
  - 收到 `MOVE:<angle>`（校准预览模式）：`attach` → 限幅后转到 `<angle>` → 保持 `800 ms` 后 `detach()`，方便用户在墙边比划摇臂位置。
- **防重入与状态一致性**：动作执行中（`busy == true`）收到新的 `ON` / `OFF` 请求直接忽略，待当前动作完成并 `Notify` 后再接受新指令。
- **串口调试指令**（115200 bps，换行结尾）：支持 `on`、`off`、`mid`、`move <angle>`、`cfg`（打印当前配置）、`set <on> <off> <mid> <ms>`，方便先在电脑端完成硬件验证。

---

## 5. BLE GATT 通信协议（Android & iOS 通用）

- **广播名称**：`LightSwitch-C3`
- **Service UUID**：`4fafc201-1fb5-459e-8fcc-c5c9c331914b`
- **断开自动重广播**：手机断开后固件立即恢复 BLE 广播，保证下次打开 App 可秒连。

| Characteristic | UUID | 属性 | 数据格式（UTF-8） | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| **Command** | `beb5483e-36e1-4688-b7f5-ea07361b26a8` | Write / Write Without Response | `ON` / `OFF` / `MID` / `MOVE:120` | 触发开关动作或实时预览角度 |
| **Config** | `beb5483e-36e1-4688-b7f5-ea07361b26a9` | Read / Write | `{"on":125,"off":55,"mid":90,"ms":400}` | 读取或更新角度配置，写入时自动限幅并存入 NVS |
| **State** | `beb5483e-36e1-4688-b7f5-ea07361b26aa` | Read / Notify | `{"state":"ON","busy":false}` | `state` 取值 `ON` / `OFF` / `UNKNOWN`；动作开始和结束主动 Notify |

---

## 6. Flutter App 设计（Android 优先）

### 6.1 依赖与权限
- 依赖：`flutter_blue_plus`、`permission_handler`、`shared_preferences`
- Android 权限（`AndroidManifest.xml`）：
  - Android 12+（API 31+）：`BLUETOOTH_SCAN`（`neverForLocation`）、`BLUETOOTH_CONNECT`
  - Android 11 及以下：`BLUETOOTH`、`BLUETOOTH_ADMIN`、`ACCESS_FINE_LOCATION`

### 6.2 页面与交互
1. **主控页（`HomePage`）**：
   - 顶部连接状态栏：显示连接状态（已连接 / 连接中 / 未连接），记住上次连接设备的 MAC 地址，启动 App 时自动尝试重连；提供“扫描连接”按钮（按 Service UUID 或名称 `LightSwitch-C3` 过滤）。
   - 中间主操作区：大号**开灯**与**关灯**按钮；当 `busy == true` 时按钮置灰显示进度，收到固件 `State` Notify 后更新当前推算状态。
   - 底部快捷入口：**归中位**按钮、右上角进入**角度校准页**。
2. **角度校准页（`CalibratePage`）**：
   - 4 个滑块：`开灯角度 (10°~170°)`、`关灯角度 (10°~170°)`、`中位角度 (10°~170°)`、`按压时长 (150~1500ms)`。
   - 每个角度滑块旁配**“试转”**按钮，点击发送 `MOVE:<angle>` 实时观察摇臂角度。
   - 底部**“保存到设备”**按钮写入 `Config` Characteristic，并弹出保存成功/失败提示。

### 6.3 错误处理
- 蓝牙未开启时在主控页提示开启蓝牙；
- 权限被拒绝时引导重新授权或打开系统设置；
- 蓝牙意外断开时清理状态并显示“重新连接”按钮，不闪退。

---

## 7. 验证与验收标准

1. **阶段 1（ESP32-C3 固件验收）**：
   - `arduino-cli` 成功编译并烧录至 `COM5`；
   - 串口发送 `on` / `off` / `mid` / `move 110`，MG90S 平稳转动且动作结束后自动释放 PWM（无嗡嗡声）；
   - 断电重插 USB 后串口输入 `cfg`，确认自定义角度参数已从 NVS 正确恢复；
   - 手机蓝牙扫描可见 `LightSwitch-C3`。
2. **阶段 2（Flutter Android App 验收）**：
   - `flutter analyze` 与单元测试（JSON 序列化、参数限幅、命令解析）全部通过；
   - 成功构建 `app-release.apk`（或 `app-debug.apk`）；
   - Android 手机安装后能扫描并连接 `LightSwitch-C3`，完成开灯、关灯、角度试转、保存配置与重连测试。
