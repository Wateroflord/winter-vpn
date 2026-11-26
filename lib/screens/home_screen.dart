import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine.dart';
import '../invite.dart';
import '../main.dart' show buildNumber, startupConnect, startupInvite;
import '../theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _engine = Engine.I;
  bool _openedAuth = false;
  bool _askedInvite = false;
  bool _officialTs = false;
  final Map<String, String> _pings = {};

  @override
  void initState() {
    super.initState();
    _engine.addListener(_changed);
    _engine.officialTailscaleInstalled().then((v) {
      if (mounted) setState(() => _officialTs = v);
    });
  }

  @override
  void dispose() {
    _engine.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // Создание сети: как только движок дал ссылку для входа — открыть браузер (один раз).
    if (_engine.authUrl.isNotEmpty && !_openedAuth && _engine.state == VpnState.needsLogin && _waitingLogin) {
      _openedAuth = true;
      launchUrl(Uri.parse(_engine.authUrl), mode: LaunchMode.externalApplication);
    }
    if (_engine.state == VpnState.running) _waitingLogin = false;
    // Открыли ссылкой-приглашением — предложить войти.
    final inv = startupInvite;
    if (inv != null && !_askedInvite && _engine.state != VpnState.unknown && _engine.state != VpnState.noEngine) {
      _askedInvite = true;
      startupInvite = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _confirmInvite(inv));
    }
    // Открыли ссылкой wintervpn://connect (кнопка «Включить Winter VPN» в чате).
    if (startupConnect && _engine.state == VpnState.stopped && !_engine.busy) {
      startupConnect = false;
      _run(_engine.connect);
    } else if (startupConnect && _engine.state == VpnState.running) {
      startupConnect = false;
    }
  }

  bool _waitingLogin = false;

  Future<bool> _run(Future<void> Function() f, {String? ok}) async {
    try {
      await f();
      if (ok != null && mounted) toast(context, ok);
      return true;
    } catch (e) {
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Не получилось'),
            content: SelectableText('$e'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ОК'))],
          ),
        );
      }
      return false;
    }
  }

  bool get _inNetwork => _engine.state == VpnState.running || _engine.state == VpnState.stopped;

  /// Открыли ссылкой-приглашением.
  Future<void> _confirmInvite(InviteData inv) async {
    if (_inNetwork) {
      await _acceptInvite(inv); // уже в сети — сразу включить и открыть чат
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Войти в сеть друга?'),
        content: Text(inv.chatLink != null
            ? 'Тебя пригласили в сеть Winter VPN и в Winter Chat. Войти? Потом сам откроется чат.'
            : 'Тебя пригласили в сеть Winter VPN. Войти?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Войти')),
        ],
      ),
    );
    if (ok == true) await _acceptInvite(inv);
  }

  /// Войти в сеть по приглашению и, если оно «на всё», открыть Winter Chat.
  Future<void> _acceptInvite(InviteData inv) async {
    if (_inNetwork) {
      if (_engine.state == VpnState.stopped && !await _run(_engine.connect)) return;
      if (inv.chatLink != null) {
        await _openChat(inv);
      } else if (mounted) {
        toast(context, 'Ты уже в сети «${_engine.networkName}». Чтобы войти в другую — меню ⋮ → «Выйти из сети», потом открой приглашение снова.');
      }
      return;
    }
    if (!await _run(() => _engine.join(inv.key), ok: 'Готово! Ты в сети Winter VPN')) return;
    if (inv.chatLink != null) await _openChat(inv);
  }

  Future<void> _openChat(InviteData inv) async {
    var opened = false;
    try {
      opened = await launchUrl(inv.chatLink!, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (opened || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Поставь Winter Chat'),
        content: SelectableText(
          'Winter Chat не установлен. Поставь его через Winter Hub и при регистрации впиши:\n\n'
          'Адрес сервера: ${inv.chat}${inv.code.isEmpty ? '' : '\nКод регистрации: ${inv.code}'}',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ОК'))],
      ),
    );
  }

  Future<void> _joinDialog() async {
    final c = TextEditingController();
    final inv = await showDialog<InviteData>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Войти по приглашению'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Вставь код приглашения, который прислал владелец сети (можно всё сообщение целиком).', style: W.small),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Код приглашения', hintText: 'tskey-auth-…'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final k = Invite.parseFull(c.text);
              if (k == null) {
                toast(ctx, 'Не вижу код — он начинается с tskey-auth-');
                return;
              }
              Navigator.pop(ctx, k);
            },
            child: const Text('Войти'),
          ),
        ],
      ),
    );
    if (inv != null) await _acceptInvite(inv);
  }

  Future<void> _create() async {
    _openedAuth = false;
    _waitingLogin = true;
    await _run(_engine.createNetwork);
    if (_engine.authUrl.isNotEmpty && !_openedAuth) {
      _openedAuth = true;
      await launchUrl(Uri.parse(_engine.authUrl), mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _engine.myName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Имя этого компьютера в сети'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(helperText: 'Латинские буквы, цифры и дефис — например, vasya-pc'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Сохранить')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) await _run(() => _engine.rename(name), ok: 'Имя изменено');
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из сети?'),
        content: const Text('Компьютер отключится от сети друзей. Вернуться можно по приглашению (или войдя заново, если это твоя сеть).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти', style: TextStyle(color: W.bad))),
        ],
      ),
    );
    if (ok == true) await _run(_engine.leaveNetwork);
  }

  void _copy(String text, [String done = 'Скопировано']) {
    Clipboard.setData(ClipboardData(text: text));
    toast(context, done);
  }

  Future<void> _ping(Peer p) async {
    setState(() => _pings[p.ip] = '…');
    final r = await _engine.ping(p.ip);
    if (mounted) setState(() => _pings[p.ip] = r);
  }

  @override
  Widget build(BuildContext context) {
    final e = _engine;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.ac_unit, color: W.ice, size: 22),
            SizedBox(width: 10),
            Text('Winter VPN'),
          ],
        ),
        actions: [
          if (e.state == VpnState.running || e.state == VpnState.stopped)
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'invite':
                    showDialog<void>(context: context, builder: (_) => const InviteDialog());
                  case 'join':
                    _joinDialog();
                  case 'machines':
                    launchUrl(Uri.parse(Invite.machinesPage), mode: LaunchMode.externalApplication);
                  case 'leave':
                    _leave();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'invite', child: Text('Пригласить друга')),
                PopupMenuItem(value: 'join', child: Text('Войти в другую сеть по приглашению')),
                PopupMenuItem(value: 'machines', child: Text('Все устройства сети (для владельца)')),
                PopupMenuItem(value: 'leave', child: Text('Выйти из сети', style: TextStyle(color: W.bad))),
              ],
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            children: [
              if (_officialTs) _warn('На компьютере работает и официальный Tailscale. Две такие сети одновременно могут мешать друг другу — лучше выключи одну из них.'),
              ..._body(e),
              const SizedBox(height: 18),
              Text(
                'Winter VPN · сборка $buildNumber${e.engineVersion.isEmpty ? '' : ' · движок ${e.engineVersion.split('-').first}'}\n'
                'Основано на открытом коде Tailscale (BSD-3). Сеть создаётся в бесплатном аккаунте Tailscale владельца.',
                textAlign: TextAlign.center,
                style: W.small,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(Engine e) {
    switch (e.state) {
      case VpnState.unknown:
        return const [Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator()))];
      case VpnState.noEngine:
        return [_noEngine(e)];
      case VpnState.needsLogin:
        return _onboarding(e);
      case VpnState.needsApproval:
        return [
          _card(
            icon: Icons.hourglass_top,
            color: W.warn,
            title: 'Ждём одобрения владельца сети',
            text: 'Владелец сети должен одобрить этот компьютер в панели управления (Machines).',
            actions: [
              OutlinedButton(
                onPressed: () => launchUrl(Uri.parse(Invite.machinesPage), mode: LaunchMode.externalApplication),
                child: const Text('Открыть панель'),
              ),
            ],
          ),
        ];
      case VpnState.stopped:
      case VpnState.starting:
      case VpnState.running:
        return [_status(e), const SizedBox(height: 14), _peers(e), const SizedBox(height: 14), _gamesHint()];
    }
  }

  Widget _warn(String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: W.warn.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: W.warn.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber, color: W.warn),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: W.warn))),
          ],
        ),
      );

  Widget _card({
    required IconData icon,
    required Color color,
    required String title,
    required String text,
    List<Widget> actions = const [],
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: W.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: W.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: W.h2)),
            ],
          ),
          const SizedBox(height: 10),
          Text(text, style: W.body.copyWith(color: W.muted)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }

  Widget _noEngine(Engine e) {
    return _card(
      icon: Icons.power_off_outlined,
      color: W.bad,
      title: 'Служба Winter VPN не запущена',
      text: 'Движок Winter VPN работает как служба Windows. Запусти её (Windows спросит разрешение) — '
          'или «Починить», если не помогло.\n\n${e.engineError ?? ''}',
      actions: [
        FilledButton.icon(
          onPressed: () => _run(e.startService),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Запустить службу'),
        ),
        OutlinedButton.icon(
          onPressed: () => _run(e.repairService),
          icon: const Icon(Icons.build_outlined),
          label: const Text('Починить'),
        ),
      ],
    );
  }

  List<Widget> _onboarding(Engine e) {
    final waiting = _waitingLogin && e.authUrl.isNotEmpty;
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 4, 4, 14),
        child: Text(
          'Своя сеть для друзей, как Radmin VPN: Winter Chat, игры по IP и файлы напрямую — '
          'без «белого» IP и проброса портов.',
          style: W.body,
        ),
      ),
      _card(
        icon: Icons.mail_outline,
        color: W.good,
        title: 'Меня пригласили',
        text: 'Друг прислал код приглашения или ссылку wintervpn://… — войди в его сеть.',
        actions: [
          FilledButton.icon(
            onPressed: e.busy ? null : _joinDialog,
            icon: const Icon(Icons.login),
            label: const Text('Войти по приглашению'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      _card(
        icon: Icons.hub_outlined,
        color: W.ice,
        title: 'Создать свою сеть',
        text: 'Для того, у кого стоит сервер Winter Chat или кто хостит игры. Откроется браузер: войди через Google, '
            'Microsoft или GitHub (это бесплатный аккаунт Tailscale — на нём держится сеть). Потом пригласи друзей.',
        actions: [
          FilledButton.icon(
            onPressed: e.busy ? null : _create,
            icon: const Icon(Icons.add),
            label: const Text('Создать сеть'),
          ),
          if (waiting)
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(e.authUrl), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_browser),
              label: const Text('Открыть вход ещё раз'),
            ),
        ],
      ),
      if (waiting)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Expanded(child: Text('Жду, пока ты войдёшь в браузере…', style: W.small)),
            ],
          ),
        ),
    ];
  }

  Widget _status(Engine e) {
    final on = e.state == VpnState.running;
    final starting = e.state == VpnState.starting || e.busy;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: on ? [const Color(0xFF123A52), W.surface] : [W.surface2, W.surface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? W.ice.withValues(alpha: 0.5) : W.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(on ? Icons.shield : Icons.shield_outlined, size: 44, color: on ? W.ice : W.muted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(starting ? 'Подключаюсь…' : (on ? 'Подключено' : 'Выключено'), style: W.h1.copyWith(fontSize: 24)),
                    if (e.networkName.isNotEmpty) Text('Сеть: ${e.networkName}', style: W.small),
                  ],
                ),
              ),
              Transform.scale(
                scale: 1.3,
                child: Switch(
                  value: on,
                  onChanged: e.busy ? null : (v) => _run(v ? e.connect : e.disconnect),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _pill(Icons.computer, e.myName.isEmpty ? 'этот компьютер' : e.myName, onTap: _rename, tooltip: 'Сменить имя'),
              if (e.myIp.isNotEmpty) _pill(Icons.copy, e.myIp, onTap: () => _copy(e.myIp, 'Адрес скопирован'), tooltip: 'Мой адрес в сети — скопировать'),
              _pill(Icons.person_add_alt, 'Пригласить друга',
                  onTap: () => showDialog<void>(context: context, builder: (_) => const InviteDialog()), accent: true),
            ],
          ),
          if (e.health.isNotEmpty && on) ...[
            const SizedBox(height: 10),
            for (final h in e.health.take(2)) Text('⚠ $h', style: const TextStyle(color: W.warn, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, {VoidCallback? onTap, String? tooltip, bool accent = false}) {
    final child = InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: accent ? W.ice.withValues(alpha: 0.15) : W.surface3,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent ? W.ice.withValues(alpha: 0.5) : W.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: accent ? W.ice : W.muted),
            const SizedBox(width: 7),
            Text(text, style: TextStyle(color: accent ? W.ice : W.text, fontWeight: FontWeight.w600, fontFamily: text.contains('.') ? 'monospace' : null)),
          ],
        ),
      ),
    );
    return tooltip == null ? child : Tooltip(message: tooltip, child: child);
  }

  IconData _osIcon(String os) => switch (os.toLowerCase()) {
        'windows' => Icons.desktop_windows_outlined,
        'android' => Icons.phone_android,
        'ios' => Icons.phone_iphone,
        'macos' => Icons.laptop_mac,
        'linux' => Icons.terminal,
        _ => Icons.devices_other,
      };

  Widget _peers(Engine e) {
    return Container(
      decoration: BoxDecoration(
        color: W.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: W.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Text('Устройства в сети · ${e.peers.where((p) => p.online).length} в сети из ${e.peers.length}', style: W.h2.copyWith(fontSize: 16)),
          ),
          if (e.peers.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 6, 18, 18),
              child: Text('Пока никого. Нажми «Пригласить друга» и отправь ему приглашение.', style: W.small),
            ),
          for (final p in e.peers)
            ListTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(_osIcon(p.os), color: p.online ? W.text : W.muted),
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: p.online ? W.good : W.muted,
                        shape: BoxShape.circle,
                        border: Border.all(color: W.surface, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
              title: Text(p.name, style: TextStyle(color: p.online ? W.text : W.muted, fontWeight: FontWeight.w600)),
              subtitle: Text(
                [
                  p.ip,
                  if (!p.online) 'не в сети',
                  if (_pings[p.ip] != null) 'связь: ${_pings[p.ip]}',
                ].join(' · '),
                style: W.small,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(tooltip: 'Скопировать адрес', icon: const Icon(Icons.copy, size: 18), onPressed: () => _copy(p.ip, 'Адрес ${p.name} скопирован')),
                  if (p.online && e.state == VpnState.running)
                    IconButton(tooltip: 'Проверить связь', icon: const Icon(Icons.network_ping, size: 18), onPressed: () => _ping(p)),
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _gamesHint() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: W.surface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: W.border),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Как пользоваться', style: TextStyle(fontWeight: FontWeight.w700, color: W.text)),
            SizedBox(height: 6),
            Text(
              '• Winter Chat: друзья вводят адрес сервера в этой сети (100.x.x.x:8090). Приложение чата и само переключается на него.\n'
              '• Игры: подключайся к другу по его адресу 100.x.x.x (кнопка «копировать» рядом с именем). '
              'Игры, которые ищут лобби только «в локальной сети», могут друга не увидеть — тогда вводи адрес вручную.\n'
              '• «Связь: напрямую» — быстро; «через ретранслятор» — работает, но пинг выше.',
              style: W.small,
            ),
          ],
        ),
      );
}

/// Пригласить друга: владелец создаёт код в панели управления, приложение делает из него приглашение.
class InviteDialog extends StatefulWidget {
  const InviteDialog({super.key});

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _c = TextEditingController();
  String? _key;

  /// На этом ПК работает сервер Winter Chat — тогда лучше приглашать из его панели (VPN + чат одной ссылкой).
  bool _chatServer = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final k = p.getString('invite_key');
      if (k != null && mounted) setState(() => _key = k);
    });
    _checkChatServer();
  }

  Future<void> _checkChatServer() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:8090/api/wc/info'));
      final res = await req.close().timeout(const Duration(seconds: 3));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 3));
      if (body.contains('winter-chat') && mounted) setState(() => _chatServer = true);
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Widget _chatServerNote() => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: W.good.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: W.good.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'На этом компьютере работает сервер Winter Chat. Приглашение сразу в VPN и в чат (одна ссылка: '
              'друг входит в сеть, и сам открывается чат с адресом и кодом) — в панели сервера.',
              style: TextStyle(color: W.good),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => launchUrl(Uri.parse('http://localhost:8090'), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: const Text('Открыть панель сервера'),
            ),
          ],
        ),
      );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final k = Invite.parse(_c.text);
    if (k == null) {
      toast(context, 'Не вижу код — он начинается с tskey-auth-');
      return;
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('invite_key', k);
    setState(() => _key = k);
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    return AlertDialog(
      title: const Text('Пригласить друга'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_chatServer) _chatServerNote(),
              key == null ? _create() : _share(key),
            ],
          ),
        ),
      ),
      actions: [
        if (key != null)
          TextButton(onPressed: () => setState(() => _key = null), child: const Text('Другой код')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
      ],
    );
  }

  Widget _create() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Код приглашения создаёт владелец сети — один раз, потом им можно приглашать всех друзей.', style: W.body),
        const SizedBox(height: 12),
        const Text(
          '1. Нажми кнопку ниже — откроется панель управления сетью.\n'
          '2. «Generate auth key…» → включи «Reusable» (многоразовый), срок — 90 дней → «Generate key».\n'
          '3. Скопируй код (tskey-auth-…) и вставь сюда.',
          style: W.small,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse(Invite.keysPage), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_browser),
          label: const Text('Открыть панель (Keys)'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          decoration: const InputDecoration(labelText: 'Код приглашения', hintText: 'tskey-auth-…'),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 10),
        FilledButton(onPressed: _save, child: const Text('Готово')),
        const SizedBox(height: 10),
        const Text('Код — как пароль от сети: давай его только друзьям. Через 90 дней создай новый (кто уже вошёл — останется в сети).',
            style: W.small),
      ],
    );
  }

  Widget _share(String key) {
    final msg = Invite.message(key);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Отправь другу это сообщение (например, в Winter Chat — на телефоне ссылка откроется одним тапом):', style: W.body),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: W.surface2, borderRadius: BorderRadius.circular(12), border: Border.all(color: W.border)),
          child: SelectableText(msg, style: const TextStyle(fontSize: 12.5, color: W.text)),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: msg));
                toast(context, 'Приглашение скопировано');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Скопировать приглашение'),
            ),
            OutlinedButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: Invite.link(key)));
                toast(context, 'Ссылка скопирована');
              },
              child: const Text('Только ссылку'),
            ),
          ],
        ),
      ],
    );
  }
}
