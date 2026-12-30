import 'dart:convert';

import '../constants/ble_constants.dart';

/// 开关推算状态枚举
enum SwitchPowerState {
  unknown,
  on,
  off;

  static SwitchPowerState fromWire(String? raw) {
    switch (raw?.toUpperCase()) {
      case 'ON':
        return SwitchPowerState.on;
      case 'OFF':
        return SwitchPowerState.off;
      default:
        return SwitchPowerState.unknown;
    }
  }

  String get label {
    switch (this) {
      case SwitchPowerState.on:
        return '已开灯';
      case SwitchPowerState.off:
        return '已关灯';
      case SwitchPowerState.unknown:
        return '状态未知';
    }
  }
}

/// 舵机角度与按压时长配置模型
class SwitchConfig {
  const SwitchConfig({
    required this.onAngle,
    required this.offAngle,
    required this.midAngle,
    required this.pressMs,
  });

  static const SwitchConfig defaults = SwitchConfig(
    onAngle: BleConstants.defaultOnAngle,
    offAngle: BleConstants.defaultOffAngle,
    midAngle: BleConstants.defaultMidAngle,
    pressMs: BleConstants.defaultPressMs,
  );

  final int onAngle;
  final int offAngle;
  final int midAngle;
  final int pressMs;

  /// 将参数夹紧到固件允许的安全范围
  SwitchConfig clamped() {
    return SwitchConfig(
      onAngle: onAngle.clamp(BleConstants.angleMin, BleConstants.angleMax),
      offAngle: offAngle.clamp(BleConstants.angleMin, BleConstants.angleMax),
      midAngle: midAngle.clamp(BleConstants.angleMin, BleConstants.angleMax),
      pressMs: pressMs.clamp(BleConstants.pressMsMin, BleConstants.pressMsMax),
    );
  }

  SwitchConfig copyWith({
    int? onAngle,
    int? offAngle,
    int? midAngle,
    int? pressMs,
  }) {
    return SwitchConfig(
      onAngle: onAngle ?? this.onAngle,
      offAngle: offAngle ?? this.offAngle,
      midAngle: midAngle ?? this.midAngle,
      pressMs: pressMs ?? this.pressMs,
    ).clamped();
  }

  String toJsonString() {
    final safe = clamped();
    return jsonEncode({
      'on': safe.onAngle,
      'off': safe.offAngle,
      'mid': safe.midAngle,
      'ms': safe.pressMs,
    });
  }

  /// 容错解析固件返回的 JSON；非法或缺失字段安全回退到 fallback
  static SwitchConfig fromJsonString(
    String raw, {
    SwitchConfig fallback = defaults,
  }) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return fallback.clamped();
      }
      return SwitchConfig(
        onAngle: _readInt(decoded['on'], fallback.onAngle),
        offAngle: _readInt(decoded['off'], fallback.offAngle),
        midAngle: _readInt(decoded['mid'], fallback.midAngle),
        pressMs: _readInt(decoded['ms'], fallback.pressMs),
      ).clamped();
    } catch (_) {
      return fallback.clamped();
    }
  }

  static int _readInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    return other is SwitchConfig &&
        other.onAngle == onAngle &&
        other.offAngle == offAngle &&
        other.midAngle == midAngle &&
        other.pressMs == pressMs;
  }

  @override
  int get hashCode => Object.hash(onAngle, offAngle, midAngle, pressMs);
}

/// 固件上报的实时开关状态模型
class SwitchStatus {
  const SwitchStatus({
    required this.state,
    required this.busy,
    this.authenticated = false,
    this.errCode = '',
  });

  static const SwitchStatus initial = SwitchStatus(
    state: SwitchPowerState.unknown,
    busy: false,
    authenticated: false,
    errCode: '',
  );

  final SwitchPowerState state;
  final bool busy;
  final bool authenticated;
  final String errCode;

  static SwitchStatus fromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return initial;
      }
      return SwitchStatus(
        state: SwitchPowerState.fromWire(decoded['state']?.toString()),
        busy: decoded['busy'] == true,
        authenticated: decoded['auth'] == true,
        errCode: decoded['err']?.toString() ?? '',
      );
    } catch (_) {
      return initial;
    }
  }
}
