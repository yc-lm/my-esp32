import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/ble_constants.dart';
import '../models/switch_config.dart';

/// 蓝牙连接状态
enum BleConnStatus {
  disconnected,
  scanning,
  connecting,
  connected;

  String get label {
    switch (this) {
      case BleConnStatus.disconnected:
        return '未连接';
      case BleConnStatus.scanning:
        return '正在扫描...';
      case BleConnStatus.connecting:
        return '正在连接...';
      case BleConnStatus.connected:
        return '已连接';
    }
  }
}

/// 封装 ESP32-C3 蓝牙开关 GATT 通信与 6 位 PIN 鉴权的客户端
class SwitchBleClient extends ChangeNotifier {
  BleConnStatus _connStatus = BleConnStatus.disconnected;
  SwitchStatus _switchStatus = SwitchStatus.initial;
  SwitchConfig _config = SwitchConfig.defaults;
  String _pin = BleConstants.defaultPin;
  String? _errorMessage;
  String? _connectedName;
  String? _lastDeviceId;
  List<ScanResult> _scanResults = const [];

  BluetoothDevice? _device;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _cfgChar;
  BluetoothCharacteristic? _stateChar;

  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<bool>? _isScanningSub;
  StreamSubscription<BluetoothConnectionState>? _connStateSub;
  StreamSubscription<List<int>>? _stateNotifySub;

  BleConnStatus get connStatus => _connStatus;
  SwitchStatus get switchStatus => _switchStatus;
  SwitchConfig get config => _config;
  String get savedPin => _pin;
  String? get errorMessage => _errorMessage;
  String? get connectedName => _connectedName;
  String? get lastDeviceId => _lastDeviceId;
  List<ScanResult> get scanResults => _scanResults;
  bool get isConnected => _connStatus == BleConnStatus.connected;
  bool get isAuthenticated => isConnected && _switchStatus.authenticated;

  /// 初始化：加载上次记住的设备与 PIN 码，并尝试自动重连
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _lastDeviceId = prefs.getString(BleConstants.prefLastDeviceId);
    final storedPin = prefs.getString(BleConstants.prefPin);
    if (storedPin != null && isValidPin(storedPin)) {
      _pin = storedPin;
    }
    notifyListeners();
    if (_lastDeviceId != null && _lastDeviceId!.isNotEmpty) {
      await tryAutoReconnect();
    }
  }

  /// 校验是否为 6 位纯数字密码
  static bool isValidPin(String pin) {
    return RegExp(r'^\d{6}$').hasMatch(pin);
  }

  /// 申请 Android 蓝牙扫描与连接权限
  Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return true;

    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final scanOk = statuses[Permission.bluetoothScan]?.isGranted == true ||
        statuses[Permission.locationWhenInUse]?.isGranted == true;
    final connectOk = statuses[Permission.bluetoothConnect]?.isGranted == true ||
        statuses[Permission.bluetoothConnect]?.isLimited == true ||
        statuses[Permission.locationWhenInUse]?.isGranted == true;

    if (!scanOk || !connectOk) {
      _setError('请授予“附近的设备/蓝牙”权限后再连接开关');
      return false;
    }
    return true;
  }

  /// 检查手机系统蓝牙是否已开启
  Future<bool> _ensureAdapterOn() async {
    final state = await FlutterBluePlus.adapterState.first;
    if (state != BluetoothAdapterState.on) {
      _setError('请先打开手机蓝牙');
      return false;
    }
    return true;
  }

  /// 自动重连上次连接成功的设备
  Future<void> tryAutoReconnect() async {
    final id = _lastDeviceId;
    if (id == null || id.isEmpty || isConnected) return;
    if (!await ensurePermissions()) return;
    if (!await _ensureAdapterOn()) return;

    try {
      final device = BluetoothDevice.fromId(id);
      await connect(device, silentError: true);
    } catch (_) {
      _resetConnectionState();
    }
  }

  /// 扫描周围 BLE 设备，优先将 LightSwitch-C3 排在最前面
  Future<void> startScan() async {
    _clearError();
    if (!await ensurePermissions()) return;
    if (!await _ensureAdapterOn()) return;

    await stopScan();
    _scanResults = const [];
    _connStatus = BleConnStatus.scanning;
    notifyListeners();

    _scanSub = FlutterBluePlus.scanResults.listen((results) {
      final filtered = results.where((r) {
        final name = _resolveDeviceName(r);
        final hasSvc = r.advertisementData.serviceUuids.any(
          (u) => u.str.toLowerCase() == BleConstants.serviceUuid.toLowerCase(),
        );
        return name.isNotEmpty || hasSvc;
      }).toList();

      filtered.sort((a, b) {
        final aTarget = _isTargetDevice(a) ? 0 : 1;
        final bTarget = _isTargetDevice(b) ? 0 : 1;
        if (aTarget != bTarget) return aTarget.compareTo(bTarget);
        return b.rssi.compareTo(a.rssi);
      });

      _scanResults = filtered;
      notifyListeners();
    });

    _isScanningSub = FlutterBluePlus.isScanning.listen((scanning) {
      if (!scanning && _connStatus == BleConnStatus.scanning) {
        _connStatus = BleConnStatus.disconnected;
        notifyListeners();
      }
    });

    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));
    } catch (e) {
      _connStatus = BleConnStatus.disconnected;
      _setError('扫描失败：$e');
    }
  }

  Future<void> stopScan() async {
    await _scanSub?.cancel();
    _scanSub = null;
    await _isScanningSub?.cancel();
    _isScanningSub = null;
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    if (_connStatus == BleConnStatus.scanning) {
      _connStatus = BleConnStatus.disconnected;
      notifyListeners();
    }
  }

  /// 连接指定蓝牙设备并自动发送已保存的 6 位 PIN 鉴权
  Future<void> connect(BluetoothDevice device, {bool silentError = false}) async {
    _clearError();
    await stopScan();
    await disconnect();

    _connStatus = BleConnStatus.connecting;
    notifyListeners();

    try {
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 10),
      );
      _device = device;

      _connStateSub = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _resetConnectionState();
        }
      });

      final services = await device.discoverServices();
      final targetSvc = services.cast<BluetoothService?>().firstWhere(
            (s) =>
                s != null &&
                s.uuid.str.toLowerCase() ==
                    BleConstants.serviceUuid.toLowerCase(),
            orElse: () => null,
          );

      if (targetSvc == null) {
        throw Exception('未找到开关控制器蓝牙服务，请确认选中的是 LightSwitch-C3');
      }

      for (final c in targetSvc.characteristics) {
        final id = c.uuid.str.toLowerCase();
        if (id == BleConstants.cmdCharUuid.toLowerCase()) {
          _cmdChar = c;
        } else if (id == BleConstants.cfgCharUuid.toLowerCase()) {
          _cfgChar = c;
        } else if (id == BleConstants.stateCharUuid.toLowerCase()) {
          _stateChar = c;
        }
      }

      if (_cmdChar == null || _cfgChar == null || _stateChar == null) {
        throw Exception('设备特征值不完整，请确认固件版本');
      }

      // 订阅状态通知
      await _stateChar!.setNotifyValue(true);
      _stateNotifySub = _stateChar!.onValueReceived.listen((bytes) {
        final text = utf8.decode(bytes, allowMalformed: true);
        _applySwitchStatus(SwitchStatus.fromJsonString(text));
      });

      // 读取当前配置与状态
      await refreshFromDevice();

      _connectedName = device.platformName.isNotEmpty
          ? device.platformName
          : BleConstants.deviceName;
      _lastDeviceId = device.remoteId.str;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(BleConstants.prefLastDeviceId, _lastDeviceId!);

      _connStatus = BleConnStatus.connected;
      notifyListeners();

      // 连上后若本地已记住 6 位密码则自动鉴权，否则提示用户输入
      if (isValidPin(_pin)) {
        await authenticate(_pin);
      } else {
        _setError('首次连接，请点击“输入密码”输入 6 位设备密码');
      }
    } catch (e) {
      await disconnect();
      if (!silentError) {
        _setError('连接失败：$e');
      }
    }
  }

  void _applySwitchStatus(SwitchStatus next) {
    _switchStatus = next;
    switch (next.errCode) {
      case 'BAD_PIN':
        _errorMessage = '密码错误，请点击“输入密码”重新验证';
        break;
      case 'LOCKED':
        _errorMessage = '密码连续输错次数过多，已锁定 10 秒';
        break;
      case 'AUTH_REQUIRED':
        _errorMessage = '请先输入 6 位设备密码完成验证';
        break;
      case 'BAD_PIN_FORMAT':
        _errorMessage = '新密码必须是 6 位纯数字';
        break;
      default:
        if (next.authenticated) {
          _errorMessage = null;
        }
        break;
    }
    notifyListeners();
  }

  Future<void> refreshFromDevice() async {
    if (_cfgChar != null) {
      final cfgBytes = await _cfgChar!.read();
      final cfgStr = utf8.decode(cfgBytes, allowMalformed: true);
      _config = SwitchConfig.fromJsonString(cfgStr, fallback: _config);
    }
    if (_stateChar != null) {
      final stBytes = await _stateChar!.read();
      final stStr = utf8.decode(stBytes, allowMalformed: true);
      _switchStatus = SwitchStatus.fromJsonString(stStr);
    }
    notifyListeners();
  }

  Future<void> disconnect() async {
    await _stateNotifySub?.cancel();
    _stateNotifySub = null;
    await _connStateSub?.cancel();
    _connStateSub = null;
    final dev = _device;
    _device = null;
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
    _resetConnectionState();
  }

  /// 向设备发送 6 位 PIN 码进行鉴权并本地记忆
  Future<void> authenticate(String pin) async {
    final trimmed = pin.trim();
    if (!isValidPin(trimmed)) {
      _setError('请输入 6 位纯数字密码');
      return;
    }
    if (!isConnected || _cmdChar == null) {
      _setError('设备未连接，请先连接蓝牙开关');
      return;
    }
    _pin = trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(BleConstants.prefPin, _pin);
    _clearError();
    try {
      await _cmdChar!.write(
        utf8.encode('${BleConstants.cmdAuthPrefix}$trimmed'),
        withoutResponse: false,
      );
    } catch (e) {
      _setError('发送密码验证失败：$e');
    }
  }

  /// 修改设备端 6 位 PIN 码并同步更新本地记忆
  Future<bool> updatePin(String newPin) async {
    final trimmed = newPin.trim();
    if (!isValidPin(trimmed)) {
      _setError('新密码必须是 6 位纯数字');
      return false;
    }
    if (!isAuthenticated || _cmdChar == null) {
      _setError('请先连接并通过当前密码验证');
      return false;
    }
    _clearError();
    try {
      await _cmdChar!.write(
        utf8.encode('${BleConstants.cmdSetPinPrefix}$trimmed'),
        withoutResponse: false,
      );
      _pin = trimmed;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(BleConstants.prefPin, _pin);
      notifyListeners();
      return true;
    } catch (e) {
      _setError('修改密码失败：$e');
      return false;
    }
  }

  Future<void> sendOn() => _sendControlCommand(BleConstants.cmdOn);
  Future<void> sendOff() => _sendControlCommand(BleConstants.cmdOff);
  Future<void> sendMid() => _sendControlCommand(BleConstants.cmdMid);

  Future<void> previewAngle(int angle) {
    final safe = angle.clamp(BleConstants.angleMin, BleConstants.angleMax);
    return _sendControlCommand('${BleConstants.cmdMovePrefix}$safe');
  }

  Future<void> _sendControlCommand(String cmd) async {
    if (!isConnected || _cmdChar == null) {
      _setError('设备未连接，请先连接蓝牙开关');
      return;
    }
    if (!isAuthenticated) {
      _setError('请先输入 6 位设备密码完成验证');
      return;
    }
    _clearError();
    try {
      await _cmdChar!.write(utf8.encode(cmd), withoutResponse: false);
    } catch (e) {
      _setError('发送指令失败：$e');
    }
  }

  /// 将新角度配置写入 ESP32 NVS Flash
  Future<bool> saveConfig(SwitchConfig next) async {
    if (!isAuthenticated || _cfgChar == null) {
      _setError('请先连接并通过密码验证后再保存');
      return false;
    }
    _clearError();
    final safe = next.clamped();
    try {
      await _cfgChar!.write(
        utf8.encode(safe.toJsonString()),
        withoutResponse: false,
      );
      _config = safe;
      notifyListeners();
      return true;
    } catch (e) {
      _setError('保存配置失败：$e');
      return false;
    }
  }

  bool _isTargetDevice(ScanResult r) {
    final name = _resolveDeviceName(r).toLowerCase();
    if (name.contains(BleConstants.deviceName.toLowerCase())) return true;
    return r.advertisementData.serviceUuids.any(
      (u) => u.str.toLowerCase() == BleConstants.serviceUuid.toLowerCase(),
    );
  }

  String _resolveDeviceName(ScanResult r) {
    if (r.advertisementData.advName.isNotEmpty) {
      return r.advertisementData.advName;
    }
    return r.device.platformName;
  }

  void _resetConnectionState() {
    _cmdChar = null;
    _cfgChar = null;
    _stateChar = null;
    _connectedName = null;
    _connStatus = BleConnStatus.disconnected;
    _switchStatus = SwitchStatus.initial;
    notifyListeners();
  }

  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  void _clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _isScanningSub?.cancel();
    _connStateSub?.cancel();
    _stateNotifySub?.cancel();
    super.dispose();
  }
}
