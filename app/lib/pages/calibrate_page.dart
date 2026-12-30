import 'package:flutter/material.dart';

import '../ble/switch_ble_client.dart';
import '../constants/ble_constants.dart';
import '../models/switch_config.dart';

/// 舵机角度与按压时长校准页面
class CalibratePage extends StatefulWidget {
  const CalibratePage({super.key, required this.client});

  final SwitchBleClient client;

  @override
  State<CalibratePage> createState() => _CalibratePageState();
}

class _CalibratePageState extends State<CalibratePage> {
  late int _onAngle;
  late int _offAngle;
  late int _midAngle;
  late int _pressMs;
  bool _saving = false;
  bool _updatingPin = false;
  final TextEditingController _newPinCtrl = TextEditingController();

  @override
  void dispose() {
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePin() async {
    final nextPin = _newPinCtrl.text.trim();
    if (!SwitchBleClient.isValidPin(nextPin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('新密码必须是 6 位纯数字')),
      );
      return;
    }
    setState(() => _updatingPin = true);
    final ok = await widget.client.updatePin(nextPin);
    if (!mounted) return;
    setState(() => _updatingPin = false);
    if (ok) {
      _newPinCtrl.clear();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '设备 6 位密码已更新并保存到 Flash' : '修改密码失败，请确认连接状态'),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final cfg = widget.client.config;
    _onAngle = cfg.onAngle;
    _offAngle = cfg.offAngle;
    _midAngle = cfg.midAngle;
    _pressMs = cfg.pressMs;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final next = SwitchConfig(
      onAngle: _onAngle,
      offAngle: _offAngle,
      midAngle: _midAngle,
      pressMs: _pressMs,
    );
    final ok = await widget.client.saveConfig(next);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '已保存到 ESP32 Flash（断电不丢失）' : '保存失败，请确认蓝牙连接'),
      ),
    );
  }

  void _resetDefaults() {
    setState(() {
      _onAngle = BleConstants.defaultOnAngle;
      _offAngle = BleConstants.defaultOffAngle;
      _midAngle = BleConstants.defaultMidAngle;
      _pressMs = BleConstants.defaultPressMs;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.client,
      builder: (context, _) {
        final canOperate =
            widget.client.isAuthenticated && !widget.client.switchStatus.busy;

        return Scaffold(
          appBar: AppBar(
            title: const Text('角度校准'),
            actions: [
              TextButton(
                onPressed: _resetDefaults,
                child: const Text('恢复默认'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    '小贴士：把舵机贴到开关旁后，拖动滑块并点“试转”观察摇臂是否刚好把跷板按到底（不要顶死过头），调好后点底部“保存到设备”。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildAngleCard(
                title: '开灯角度',
                subtitle: '按压开关开灯一侧的目标角度',
                value: _onAngle,
                canTest: canOperate,
                onChanged: (v) => setState(() => _onAngle = v),
                onTest: () => widget.client.previewAngle(_onAngle),
              ),
              const SizedBox(height: 10),
              _buildAngleCard(
                title: '关灯角度',
                subtitle: '按压开关关灯一侧的目标角度',
                value: _offAngle,
                canTest: canOperate,
                onChanged: (v) => setState(() => _offAngle = v),
                onTest: () => widget.client.previewAngle(_offAngle),
              ),
              const SizedBox(height: 10),
              _buildAngleCard(
                title: '中位待机角度',
                subtitle: '按完后摇臂缩回的悬空待机位（不碰开关）',
                value: _midAngle,
                canTest: canOperate,
                onChanged: (v) => setState(() => _midAngle = v),
                onTest: () => widget.client.previewAngle(_midAngle),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '按压保持时长',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '$_pressMs ms',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        min: BleConstants.pressMsMin.toDouble(),
                        max: BleConstants.pressMsMax.toDouble(),
                        divisions: (BleConstants.pressMsMax -
                                BleConstants.pressMsMin) ~/
                            50,
                        value: _pressMs.toDouble(),
                        onChanged: (v) =>
                            setState(() => _pressMs = (v / 50).round() * 50),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed:
                    (!widget.client.isAuthenticated || _saving) ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? '正在保存...' : '保存到设备'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '修改设备 6 位蓝牙密码',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _newPinCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: BleConstants.pinLength,
                              obscureText: true,
                              decoration: const InputDecoration(
                                hintText: '输入新 6 位数字',
                                counterText: '',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: (!widget.client.isAuthenticated ||
                                    _updatingPin)
                                ? null
                                : _changePin,
                            child: Text(_updatingPin ? '提交中...' : '修改密码'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAngleCard({
    required String title,
    required String subtitle,
    required int value,
    required bool canTest,
    required ValueChanged<int> onChanged,
    required VoidCallback onTest,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  '$value°',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: canTest ? onTest : null,
                  child: const Text('试转'),
                ),
              ],
            ),
            Slider(
              min: BleConstants.angleMin.toDouble(),
              max: BleConstants.angleMax.toDouble(),
              divisions: BleConstants.angleMax - BleConstants.angleMin,
              value: value.toDouble(),
              onChanged: (v) => onChanged(v.round()),
            ),
          ],
        ),
      ),
    );
  }
}
