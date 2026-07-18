import 'package:flutter/material.dart';

import 'screens/wifi_setup_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Esp32WifiApp());
}

class Esp32WifiApp extends StatelessWidget {
  const Esp32WifiApp({super.key});

  @override
  Widget build(BuildContext context) {
    const Color seedColor = Color(0xFF315BE8);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ESP32 Wi-Fi Setup',
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
        ),
      ),
      home: const WifiSetupPage(),
    );
  }
}
