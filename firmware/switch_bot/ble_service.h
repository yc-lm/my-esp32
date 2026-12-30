#pragma once

#include "servo_ctrl.h"
#include "storage.h"

// 构造状态 JSON 字符串（含鉴权状态与可选错误码）
String stateToJson(SwitchState state, bool busy, bool authed, const char* errCode = "");

// 初始化 BLE GATT 服务端并开始广播
void bleInit(const SwitchConfig& cfg, const String& pin);

// 推送最新开关状态到已连接的手机端
void bleNotifyState(SwitchState state, bool busy);

// 将最新配置同步到 Config 特征值
void bleSyncConfigValue(const SwitchConfig& cfg);

// 同步更新运行时 PIN 码（例如串口执行 resetpin 后）
void bleSyncPin(const String& pin);

// 查询当前是否有 BLE 客户端已连接
bool bleIsConnected();

// 查询当前连接是否已通过 PIN 鉴权
bool bleIsAuthenticated();

// 在 loop() 中调用：处理断连后延迟重广播与回调触发的状态推送
void bleTick();
