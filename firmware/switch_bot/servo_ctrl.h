#pragma once

#include "storage.h"

// 开关逻辑状态枚举
enum class SwitchState {
  UNKNOWN,
  ON,
  OFF,
};

// 状态转字符串（用于 JSON 序列化）
const char* switchStateToStr(SwitchState state);

// 初始化舵机控制模块（上电保持释放状态，不主动乱转）
void servoInit(const SwitchConfig& cfg);

// 更新运行时配置参数
void servoUpdateConfig(const SwitchConfig& cfg);

// 触发开灯动作（若当前正忙返回 false）
bool servoTriggerOn();

// 触发关灯动作（若当前正忙返回 false）
bool servoTriggerOff();

// 触发归中位动作（若当前正忙返回 false）
bool servoTriggerMid();

// 校准模式：实时转到指定角度并在短暂保持后自动释放 PWM
bool servoPreviewAngle(int angle);

// 查询舵机是否处于动作执行中
bool servoIsBusy();

// 获取当前推算的开关状态
SwitchState servoGetState();

// 非阻塞轮询驱动状态机；若状态或忙闲标记发生变化则返回 true
bool servoTick();
