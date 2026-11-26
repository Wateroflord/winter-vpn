import 'package:flutter/material.dart';
import 'package:winter_core/winter_core.dart';

import 'engine.dart';
import 'invite.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

const buildNumber = String.fromEnvironment('BUILD', defaultValue: 'dev');

/// Ссылка wintervpn://join?key=..., с которой открыли приложение (из Winter Chat или браузера).
String? startupInvite;

Future<void> main(List<String> args) {
  for (final a in args) {
    final k = Invite.parse(a);
    if (k != null) startupInvite = k;
  }
  return runWinterApp(repo: 'winter-vpn', appName: 'Winter VPN', body: _main);
}

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Engine.I.start();
  runApp(WinterCrashBanner(child: const WinterVpnApp()));
}

class WinterVpnApp extends StatelessWidget {
  const WinterVpnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Winter VPN',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeScreen(),
    );
  }
}
