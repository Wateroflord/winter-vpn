/// Приглашения в сеть Winter VPN.
///
/// Код приглашения — многоразовый ключ входа сети (auth key, начинается с tskey-auth-).
/// Его создаёт владелец сети в панели управления. Ссылка wintervpn://join?key=...
/// открывает Winter VPN и сразу входит в сеть (на телефоне — одним тапом из Winter Chat).
class Invite {
  static final _keyRe = RegExp(r'tskey-auth-[A-Za-z0-9_-]+');

  /// Найти код в любом тексте: в самом коде, в ссылке или в сообщении друга.
  static String? parse(String text) {
    final t = text.trim();
    final uri = Uri.tryParse(t);
    if (uri != null && uri.scheme == 'wintervpn') {
      final k = uri.queryParameters['key'] ?? uri.queryParameters['code'];
      if (k != null && _keyRe.hasMatch(k)) return _keyRe.firstMatch(k)!.group(0);
    }
    return _keyRe.firstMatch(t)?.group(0);
  }

  static String link(String key) => 'wintervpn://join?key=${Uri.encodeQueryComponent(key)}';

  /// Текст, который владелец отправляет другу (например, в Winter Chat).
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
