import 'package:flutter/material.dart';
import 'package:winter_core/winter_core.dart';

import 'engine.dart';
import 'invite.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

const buildNumber = String.fromEnvironment('BUILD', defaultValue: 'dev');

/// Ссылка wintervpn://join?key=..., с которой открыли приложение (приглашение из панели сервера или чата).
InviteData? startupInvite;

/// Открыли ссылкой wintervpn://connect — просто включить VPN.
bool startupConnect = false;

Future<void> main(List<String> args) {
  for (final a in args) {
    final inv = Invite.parseFull(a);
    if (inv != null) startupInvite = inv;
    if (a.startsWith('wintervpn://connect')) startupConnect = true;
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
