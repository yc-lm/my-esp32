import 'package:flutter_test/flutter_test.dart';
import 'package:light_switch_app/models/switch_config.dart';

void main() {
  group('SwitchConfig', () {
    test('越界角度和时长会被安全限幅', () {
      const raw = SwitchConfig(
        onAngle: 200,
        offAngle: -10,
        midAngle: 0,
        pressMs: 9999,
      );
      final safe = raw.clamped();
      expect(safe.onAngle, 170);
      expect(safe.offAngle, 10);
      expect(safe.midAngle, 10);
      expect(safe.pressMs, 1500);
    });

    test('JSON 序列化与反序列化保持一致', () {
      const cfg = SwitchConfig(
        onAngle: 130,
        offAngle: 50,
        midAngle: 90,
        pressMs: 450,
      );
      final parsed = SwitchConfig.fromJsonString(cfg.toJsonString());
      expect(parsed, cfg);
    });

    test('残缺或非法 JSON 安全回退到 fallback', () {
      const fallback = SwitchConfig(
        onAngle: 120,
        offAngle: 60,
        midAngle: 90,
        pressMs: 500,
      );
      expect(
        SwitchConfig.fromJsonString('not-json', fallback: fallback),
        fallback,
      );
      expect(
        SwitchConfig.fromJsonString('{"on":140}', fallback: fallback),
        const SwitchConfig(
          onAngle: 140,
          offAngle: 60,
          midAngle: 90,
          pressMs: 500,
        ),
      );
    });
  });

  group('SwitchStatus', () {
    test('正确解析 ON/OFF/UNKNOWN、busy 及 auth/err 字段', () {
      final onStatus = SwitchStatus.fromJsonString(
        '{"state":"ON","busy":true,"auth":true,"err":""}',
      );
      expect(onStatus.state, SwitchPowerState.on);
      expect(onStatus.busy, isTrue);
      expect(onStatus.authenticated, isTrue);
      expect(onStatus.errCode, isEmpty);

      final badPin = SwitchStatus.fromJsonString(
        '{"state":"OFF","busy":false,"auth":false,"err":"BAD_PIN"}',
      );
      expect(badPin.state, SwitchPowerState.off);
      expect(badPin.busy, isFalse);
      expect(badPin.authenticated, isFalse);
      expect(badPin.errCode, 'BAD_PIN');

      final bad = SwitchStatus.fromJsonString('corrupted');
      expect(bad.state, SwitchPowerState.unknown);
      expect(bad.busy, isFalse);
      expect(bad.authenticated, isFalse);
    });
  });
}
