/// 与 ESP32-C3 固件 `config.h` 逐字对齐的 BLE 协议与安全限幅常量
class BleConstants {
  BleConstants._();

  static const String deviceName = 'LightSwitch-C3';
  static const String serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String cmdCharUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const String cfgCharUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a9';
  static const String stateCharUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26aa';

  static const int angleMin = 10;
  static const int angleMax = 170;
  static const int pressMsMin = 150;
  static const int pressMsMax = 1500;

  static const int defaultOnAngle = 125;
  static const int defaultOffAngle = 55;
  static const int defaultMidAngle = 90;
  static const int defaultPressMs = 400;

  static const String cmdOn = 'ON';
  static const String cmdOff = 'OFF';
  static const String cmdMid = 'MID';
  static const String cmdMovePrefix = 'MOVE:';
  static const String cmdAuthPrefix = 'AUTH:';
  static const String cmdSetPinPrefix = 'SETPIN:';

  static const String defaultPin = '';
  static const int pinLength = 6;

  static const String prefLastDeviceId = 'last_ble_device_id';
  static const String prefPin = 'ble_device_pin';
}
