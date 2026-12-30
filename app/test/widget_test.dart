import 'package:flutter_test/flutter_test.dart';
import 'package:light_switch_app/ble/switch_ble_client.dart';

void main() {
  test('SwitchBleClient 初始状态为未连接且无错误', () {
    final client = SwitchBleClient();
    expect(client.connStatus, BleConnStatus.disconnected);
    expect(client.isConnected, isFalse);
    expect(client.errorMessage, isNull);
    client.dispose();
  });
}
