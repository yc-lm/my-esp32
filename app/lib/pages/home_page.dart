import 'package:flutter/material.dart';

import '../ble/switch_ble_client.dart';
import '../constants/ble_constants.dart';
import '../models/switch_config.dart';
import 'calibrate_page.dart';

/// 蓝牙开关主控页面
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.client});

  final SwitchBleClient client;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    super.initState();
    widget.client.init();
  }

  Future<void> _openPinDialog() async {
    final controller = TextEditingController(text: widget.client.savedPin);
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('输入 6 位蓝牙密码'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: BleConstants.pinLength,
          obscureText: true,
          decoration: const InputDecoration(
            hintText: '输入 6 位数字密码',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('验证'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (pin != null && pin.isNotEmpty) {
      await widget.client.authenticate(pin);
    }
  }

  Future<void> _openScanSheet() async {
    widget.client.startScan();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: widget.client,
          builder: (context, _) {
            final results = widget.client.scanResults;
            final scanning =
                widget.client.connStatus == BleConnStatus.scanning;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '选择蓝牙开关设备',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (scanning)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          TextButton(
                            onPressed: widget.client.startScan,
                            child: const Text('重新扫描'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (results.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          scanning
                              ? '正在搜索附近的 ${BleConstants.deviceName}...'
                              : '未发现设备，请确认 ESP32-C3 已通电',
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final r = results[index];
                            final name = r.advertisementData.advName.isNotEmpty
                                ? r.advertisementData.advName
                                : (r.device.platformName.isNotEmpty
                                    ? r.device.platformName
                                    : '未知设备');
                            final isTarget = name
                                .toLowerCase()
                                .contains(BleConstants.deviceName.toLowerCase());
                            return ListTile(
                              leading: Icon(
                                Icons.bluetooth,
                                color: isTarget
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                              title: Text(
                                name,
                                style: TextStyle(
                                  fontWeight: isTarget
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                              subtitle: Text(
                                '${r.device.remoteId.str}  ·  信号 ${r.rssi} dBm',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                widget.client.connect(r.device);
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    await widget.client.stopScan();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.client,
      builder: (context, _) {
        final client = widget.client;
        final connected = client.isConnected;
        final authed = client.isAuthenticated;
        final busy = client.switchStatus.busy;
        final powerState = client.switchStatus.state;
        final canControl = connected && authed && !busy;

        return Scaffold(
          appBar: AppBar(
            title: const Text('蓝牙开关控制器'),
            actions: [
              IconButton(
                tooltip: '角度校准',
                icon: const Icon(Icons.tune),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CalibratePage(client: client),
                    ),
                  );
                },
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 连接状态卡片
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(
                          connected
                              ? Icons.bluetooth_connected
                              : Icons.bluetooth_disabled,
                          color: connected ? Colors.green : Colors.grey,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                client.connectedName ?? BleConstants.deviceName,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                connected
                                    ? (authed ? '已连接 · 密码已验证' : '已连接 · 等待密码验证')
                                    : client.connStatus.label,
                                style: TextStyle(
                                  color: connected
                                      ? (authed ? Colors.green : Colors.orange)
                                      : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (connected && !authed)
                          FilledButton(
                            onPressed: _openPinDialog,
                            child: const Text('输入密码'),
                          )
                        else if (connected)
                          OutlinedButton(
                            onPressed: client.disconnect,
                            child: const Text('断开'),
                          )
                        else
                          FilledButton(
                            onPressed:
                                client.connStatus == BleConnStatus.connecting
                                    ? null
                                    : _openScanSheet,
                            child: const Text('扫描连接'),
                          ),
                      ],
                    ),
                  ),
                ),

                if (client.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  MaterialBanner(
                    content: Text(client.errorMessage!),
                    leading: const Icon(Icons.error_outline, color: Colors.red),
                    actions: [
                      if (connected && !authed)
                        TextButton(
                          onPressed: _openPinDialog,
                          child: const Text('输入密码'),
                        )
                      else
                        TextButton(
                          onPressed: _openScanSheet,
                          child: const Text('重试'),
                        ),
                    ],
                  ),
                ],

                const Spacer(),

                // 状态显示
                Center(
                  child: Column(
                    children: [
                      Icon(
                        powerState == SwitchPowerState.on
                            ? Icons.lightbulb
                            : Icons.lightbulb_outline,
                        size: 72,
                        color: powerState == SwitchPowerState.on
                            ? Colors.amber.shade600
                            : Colors.grey,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        busy ? '舵机动作中...' : powerState.label,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '开 ${client.config.onAngle}° · 关 ${client.config.offAngle}° · 中位 ${client.config.midAngle}° · ${client.config.pressMs}ms',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // 大号开灯 / 关灯按钮
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: canControl ? client.sendOn : null,
                        icon: busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.power_settings_new, size: 28),
                        label: const Text(
                          '开灯',
                          style: TextStyle(fontSize: 20),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(76),
                          backgroundColor: Colors.amber.shade700,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: canControl ? client.sendOff : null,
                        icon: const Icon(Icons.nights_stay_outlined, size: 26),
                        label: const Text(
                          '关灯',
                          style: TextStyle(fontSize: 20),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(76),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: canControl ? client.sendMid : null,
                  icon: const Icon(Icons.center_focus_strong),
                  label: const Text('摇臂归中位'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }
}
