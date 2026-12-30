# ESP32-C3 蓝牙开关固件 (`switch_bot`)

## 硬件接线（400 孔面包板）

开发板跨骑插在 `c1~c8` 与 `g1~g8`（Type-C 朝上），MG90S 舵机三线接右侧 `j` 列：

- 红线（VCC）→ `j1`（`5V`）
- 棕线（GND）→ `j2`（`G`）
- 橙线（PWM）→ `j4`（`4` / `GPIO4`）

## 常用命令（PowerShell）

编译：
```powershell
arduino-cli compile --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc d:\my-esp32-mini\firmware\switch_bot
```

烧录到 `COM5`：
```powershell
arduino-cli upload -p COM5 --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc d:\my-esp32-mini\firmware\switch_bot
```

串口调试（115200 bps，换行结尾）：
- `on`：执行开灯按压并自动回中位
- `off`：执行关灯按压并自动回中位
- `mid`：回到中位并释放 PWM
- `move 120`：试转到指定角度（自动限幅 10°~170°）
- `cfg`：查看当前已保存配置 JSON
- `set 125 55 90 400`：设置并保存 `on / off / mid / ms`
- `state`：查看当前状态 JSON
