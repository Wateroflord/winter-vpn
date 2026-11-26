import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Устройство в сети Winter VPN.
class Peer {
  Peer({
    required this.name,
    required this.ip,
    required this.os,
    required this.online,
    required this.direct,
    required this.relay,
    this.lastSeen,
  });
  final String name;
  final String ip;
  final String os;
  final bool online;

  /// Связь напрямую (быстро) или через ретранслятор (медленнее).
  final bool direct;
  final String relay;
  final DateTime? lastSeen;
}

/// Состояние движка Winter VPN.
enum VpnState {
  /// Движок не отвечает (служба не запущена или не установлена).
  noEngine,

  /// Ещё не знаем.
  unknown,

  /// Нужно войти: создать сеть или войти по приглашению.
  needsLogin,

  /// Владелец сети должен одобрить устройство.
  needsApproval,

  /// В сети, но VPN выключен.
  stopped,
  starting,
  running,
}

/// Связь с движком Winter VPN (служба WinterVPN, собрана из открытого кода Tailscale).
/// Приложение управляет им через winter-vpn-cli.exe.
class Engine extends ChangeNotifier {
  Engine._();
  static final Engine I = Engine._();

  static const serviceName = 'WinterVPN';

  VpnState state = VpnState.unknown;
  String authUrl = '';
  String myName = '';
  String myIp = '';
  String networkName = '';
  String engineVersion = '';
  String? engineError;
  List<Peer> peers = [];
  List<String> health = [];

  Timer? _timer;
  bool _busy = false;

  /// Сейчас выполняется действие (вход, включение…).
  bool get busy => _busy;

  String? get cliPath {
    final candidates = <String>[
      for (final v in ['ProgramW6432', 'ProgramFiles'])
        if (Platform.environment[v] != null) '${Platform.environment[v]}\\Winter VPN\\winter-vpn-cli.exe',
      '${File(Platform.resolvedExecutable).parent.path}\\engine\\winter-vpn-cli.exe',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  /// Папка программы (там vpn-setup.cmd и копия движка).
  String get appDir => File(Platform.resolvedExecutable).parent.path;

  void start() {
    _timer?.cancel();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
  }

  Future<ProcessResult> _cli(List<String> args, {Duration timeout = const Duration(seconds: 15)}) async {
    final cli = cliPath;
    if (cli == null) throw 'Движок Winter VPN не найден. Переустанови Winter VPN.';
    return Process.run(cli, args, stdoutEncoding: utf8, stderrEncoding: utf8).timeout(timeout);
  }

  bool _refreshing = false;

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final r = await _cli(['status', '--json'], timeout: const Duration(seconds: 8));
      final out = '${r.stdout}'.trim();
      if (!out.startsWith('{')) {
        final err = '${r.stderr}'.trim();
        state = VpnState.noEngine;
        engineError = err.isEmpty ? 'Служба Winter VPN не отвечает' : err;
      } else {
        _parse(jsonDecode(out) as Map<String, dynamic>);
        engineError = null;
      }
    } catch (e) {
      state = VpnState.noEngine;
      engineError = e is String ? e : 'Служба Winter VPN не отвечает';
    } finally {
      _refreshing = false;
    }
    notifyListeners();
  }

  void _parse(Map<String, dynamic> j) {
    engineVersion = '${j['Version'] ?? ''}';
    authUrl = '${j['AuthURL'] ?? ''}';
    health = ((j['Health'] as List?) ?? const []).map((e) => '$e').toList();
    state = switch ('${j['BackendState']}') {
      'Running' => VpnState.running,
      'Starting' => VpnState.starting,
      'Stopped' => VpnState.stopped,
      'NeedsLogin' => VpnState.needsLogin,
      'NeedsMachineAuth' => VpnState.needsApproval,
      'NoState' => VpnState.needsLogin,
      _ => VpnState.unknown,
    };
    final self = j['Self'] as Map<String, dynamic>?;
    myName = '${self?['HostName'] ?? ''}';
    final ips = (j['TailscaleIPs'] as List?) ?? (self?['TailscaleIPs'] as List?) ?? const [];
    myIp = ips.map((e) => '$e').firstWhere((s) => s.contains('.'), orElse: () => '');
    final tn = j['CurrentTailnet'] as Map<String, dynamic>?;
    networkName = '${tn?['Name'] ?? ''}';
    final list = <Peer>[];
    final pm = j['Peer'];
    if (pm is Map) {
      for (final v in pm.values.whereType<Map>()) {
        final pips = (v['TailscaleIPs'] as List?) ?? const [];
        final ip = pips.map((e) => '$e').firstWhere((s) => s.contains('.'), orElse: () => '');
        if (ip.isEmpty) continue;
        final ls = DateTime.tryParse('${v['LastSeen'] ?? ''}');
        list.add(Peer(
          name: '${v['HostName'] ?? ''}'.isNotEmpty ? '${v['HostName']}' : '${v['DNSName'] ?? ip}',
          ip: ip,
          os: '${v['OS'] ?? ''}',
          online: v['Online'] == true,
          direct: '${v['CurAddr'] ?? ''}'.isNotEmpty,
          relay: '${v['Relay'] ?? ''}',
          lastSeen: ls == null || ls.year < 2000 ? null : ls.toLocal(),
        ));
      }
    }
    list.sort((a, b) {
      if (a.online != b.online) return a.online ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    peers = list;
  }

  Future<T> _action<T>(Future<T> Function() f) async {
    _busy = true;
    notifyListeners();
    try {
      return await f();
    } finally {
      _busy = false;
      await refresh();
    }
  }

  static String _err(ProcessResult r, String fallback) {
    final e = '${r.stderr}'.trim();
    final o = '${r.stdout}'.trim();
    final text = e.isNotEmpty ? e : o;
    if (text.contains('invalid key') || text.contains('auth key') || text.contains('authkey')) {
      return 'Код приглашения не подошёл: он неверный, просрочен или уже одноразово использован. Попроси у владельца сети новый.';
    }
    return text.isEmpty ? fallback : '$fallback\n$text';
  }

  /// Имя устройства в сети: латиница, цифры и дефис.
  static String cleanHostname(String s) {
    var h = s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-');
    h = h.replaceAll(RegExp(r'-+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    if (h.length > 40) h = h.substring(0, 40);
    return h;
  }

  String get _defaultHostname {
    final n = cleanHostname(myName.isNotEmpty ? myName : Platform.localHostname);
    return n.isEmpty ? 'winter-pc' : n;
  }

  /// Войти в сеть друга по коду приглашения.
  Future<void> join(String key, {String? hostname}) => _action(() async {
        final r = await _cli([
          'up',
          '--reset',
          '--unattended',
          '--auth-key=$key',
          '--hostname=${hostname ?? _defaultHostname}',
          '--timeout=60s',
        ], timeout: const Duration(seconds: 75));
        if (r.exitCode != 0) throw _err(r, 'Не получилось войти в сеть.');
      });

  /// Создать свою сеть (или войти в неё): откроется браузер для входа через Google/Microsoft/GitHub.
  /// Команда up ждёт, пока человек войдёт в браузере, поэтому запускаем её в фоне.
  Future<void> createNetwork() => _action(() async {
        final cli = cliPath;
        if (cli == null) throw 'Движок Winter VPN не найден. Переустанови Winter VPN.';
        await Process.start(cli, ['up', '--reset', '--unattended', '--hostname=$_defaultHostname'],
            mode: ProcessStartMode.detached);
        // Ссылку для входа движок покажет в статусе через пару секунд.
        for (var i = 0; i < 20 && authUrl.isEmpty && state != VpnState.running; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          await refresh();
        }
      });

  /// Включить VPN (уже в сети).
  Future<void> connect() => _action(() async {
        final r = await _cli(['up', '--reset', '--unattended', '--hostname=$_defaultHostname', '--timeout=30s'],
            timeout: const Duration(seconds: 45));
        if (r.exitCode != 0) throw _err(r, 'Не получилось включить Winter VPN.');
      });

  Future<void> disconnect() => _action(() async {
        final r = await _cli(['down']);
        if (r.exitCode != 0) throw _err(r, 'Не получилось выключить Winter VPN.');
      });

  /// Выйти из сети (чтобы войти в другую).
  Future<void> leaveNetwork() => _action(() async {
        final r = await _cli(['logout'], timeout: const Duration(seconds: 30));
        if (r.exitCode != 0) throw _err(r, 'Не получилось выйти из сети.');
      });

  Future<void> rename(String name) => _action(() async {
        final h = cleanHostname(name);
        if (h.isEmpty) throw 'Имя: латинские буквы, цифры и дефис';
        final r = await _cli(['set', '--hostname=$h']);
        if (r.exitCode != 0) throw _err(r, 'Не получилось сменить имя.');
      });

  /// Проверить связь с устройством: «напрямую, 12 мс» или «через ретранслятор, 80 мс».
  Future<String> ping(String ip) async {
    try {
      final r = await _cli(['ping', '--c=3', '--timeout=4s', ip], timeout: const Duration(seconds: 20));
      final lines = '${r.stdout}\n${r.stderr}'.split('\n').map((l) => l.trim()).where((l) => l.startsWith('pong')).toList();
      if (lines.isEmpty) return 'не отвечает';
      final last = lines.last;
      final ms = RegExp(r'in (\d+(?:\.\d+)?)(ms|s)').firstMatch(last);
      final time = ms == null ? '' : ', ${ms.group(1)} ${ms.group(2) == 'ms' ? 'мс' : 'с'}';
      final via = last.contains('via DERP') ? 'через ретранслятор' : 'напрямую';
      return '$via$time';
    } catch (_) {
      return 'не отвечает';
    }
  }

  /// Запустить службу Winter VPN (Windows спросит разрешение администратора).
  Future<void> startService() async {
    await Process.run('powershell', [
      '-NoProfile',
      '-WindowStyle',
      'Hidden',
      '-Command',
      "Start-Process -FilePath 'sc.exe' -ArgumentList 'start','$serviceName' -Verb RunAs -WindowStyle Hidden -Wait",
    ]);
    await Future<void>.delayed(const Duration(seconds: 2));
    await refresh();
  }

  /// Переустановить службу из папки программы (Windows спросит разрешение администратора).
  Future<void> repairService() async {
    final cmd = '$appDir\\vpn-setup.cmd';
    if (!File(cmd).existsSync()) throw 'Нет файла vpn-setup.cmd — переустанови Winter VPN.';
    await Process.run('powershell', [
      '-NoProfile',
      '-WindowStyle',
      'Hidden',
      '-Command',
      "Start-Process -FilePath '$cmd' -ArgumentList 'install' -Verb RunAs -WindowStyle Hidden -Wait",
    ]);
    await Future<void>.delayed(const Duration(seconds: 3));
    await refresh();
  }

  /// Стоит ли рядом официальный Tailscale (две VPN-сети с адресами 100.x могут мешать друг другу).
  Future<bool> officialTailscaleInstalled() async {
    try {
      final r = await Process.run('sc', ['query', 'Tailscale']);
      return r.exitCode == 0 && '${r.stdout}'.contains('RUNNING');
    } catch (_) {
      return false;
    }
  }
}
