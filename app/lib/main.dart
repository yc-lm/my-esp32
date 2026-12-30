import 'package:flutter/material.dart';

import 'ble/switch_ble_client.dart';
import 'pages/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LightSwitchApp());
}

/// ESP32-C3 蓝牙物理开关控制 App 根组件
class LightSwitchApp extends StatefulWidget {
  const LightSwitchApp({super.key});

  @override
  State<LightSwitchApp> createState() => _LightSwitchAppState();
}

class _LightSwitchAppState extends State<LightSwitchApp> {
  final SwitchBleClient _client = SwitchBleClient();

  @override
  void dispose() {
    _client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '蓝牙开关',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.amber),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.amber,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomePage(client: _client),
    );
  }
}
