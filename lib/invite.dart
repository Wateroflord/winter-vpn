/// Приглашение в сеть Winter VPN (и, если есть, сразу в Winter Chat).
class InviteData {
  const InviteData({required this.key, this.chat = '', this.code = ''});

  /// Код сети (многоразовый ключ входа, tskey-auth-…).
  final String key;

  /// Адрес сервера Winter Chat в этой сети (100.x.x.x:8090), если приглашение «на всё».
  final String chat;

  /// Код регистрации в Winter Chat.
  final String code;

  /// Ссылка, которая открывает Winter Chat с вписанным адресом и кодом.
  Uri? get chatLink => chat.isEmpty
      ? null
      : Uri(scheme: 'winterchat', host: 'join', queryParameters: {'server': chat, if (code.isNotEmpty) 'code': code});
}

/// Приглашения в сеть Winter VPN.
///
/// Код приглашения — многоразовый ключ входа сети (auth key, начинается с tskey-auth-).
/// Его создаёт владелец сети в панели управления. Ссылка wintervpn://join?key=...&chat=...&code=...
/// открывает Winter VPN, входит в сеть и сразу открывает Winter Chat (её делает панель сервера чата).
class Invite {
  static final _keyRe = RegExp(r'tskey-auth-[A-Za-z0-9_-]+');
  static final _linkRe = RegExp(r'wintervpn://\S+');

  /// Найти приглашение в любом тексте: в ссылке, в коде или в сообщении друга целиком.
  static InviteData? parseFull(String text) {
    final t = text.trim();
    final m = _linkRe.firstMatch(t);
    if (m != null) {
      final uri = Uri.tryParse(m.group(0)!);
      if (uri != null && uri.host == 'join') {
        final k = uri.queryParameters['key'] ?? uri.queryParameters['code'] ?? '';
        final key = _keyRe.firstMatch(k)?.group(0);
        if (key != null) {
          return InviteData(
            key: key,
            chat: (uri.queryParameters['chat'] ?? '').trim(),
            code: uri.queryParameters.containsKey('key') ? (uri.queryParameters['code'] ?? '').trim() : '',
          );
        }
      }
    }
    final key = _keyRe.firstMatch(t)?.group(0);
    return key == null ? null : InviteData(key: key);
  }

  /// Только код сети.
  static String? parse(String text) => parseFull(text)?.key;

  static String link(String key) => 'wintervpn://join?key=${Uri.encodeQueryComponent(key)}';

  /// Текст, который владелец отправляет другу (только VPN, без чата).
  static String message(String key) => 'Заходи в мою сеть Winter VPN ❄\n'
      '\n'
      'Телефон: поставь Winter VPN (через Winter Hub) и нажми на ссылку:\n'
      '${link(key)}\n'
      '\n'
      'ПК: поставь Winter VPN, нажми «Войти по приглашению» и вставь это сообщение целиком (или код):\n'
      '$key';

  /// Страница, где владелец создаёт код приглашения.
  static const keysPage = 'https://login.tailscale.com/admin/settings/keys';

  /// Страница со всеми устройствами сети.
  static const machinesPage = 'https://login.tailscale.com/admin/machines';
}
