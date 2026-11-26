import 'package:flutter_test/flutter_test.dart';
import 'package:winter_vpn/engine.dart';
import 'package:winter_vpn/invite.dart';

void main() {
  const key = 'tskey-auth-kAbC123CNTRL-xYz789secret';

  test('код из разных видов текста', () {
    expect(Invite.parse(key), key);
    expect(Invite.parse('  $key  '), key);
    expect(Invite.parse(Invite.link(key)), key);
    expect(Invite.parse(Invite.message(key)), key);
    expect(Invite.parse('wintervpn://join?code=$key'), key);
    expect(Invite.parse('привет'), isNull);
  });

  test('приглашение «на всё» из панели сервера чата', () {
    const link = 'wintervpn://join?key=$key&chat=100.104.115.8%3A8090&code=SNOW-7K3P-9QXA';
    final inv = Invite.parseFull('Заходи!\n$link\nПК: …')!;
    expect(inv.key, key);
    expect(inv.chat, '100.104.115.8:8090');
    expect(inv.code, 'SNOW-7K3P-9QXA');
    final chat = inv.chatLink!;
    expect(chat.scheme, 'winterchat');
    expect(chat.host, 'join');
    expect(chat.queryParameters, {'server': '100.104.115.8:8090', 'code': 'SNOW-7K3P-9QXA'});
    // Только VPN — чат не открываем.
    expect(Invite.parseFull(Invite.link(key))!.chatLink, isNull);
    expect(Invite.parseFull(key)!.chat, '');
  });

  test('имя устройства', () {
    expect(Engine.cleanHostname('Vasya PC!'), 'vasya-pc');
    expect(Engine.cleanHostname('--DESKTOP-87LQM2T--'), 'desktop-87lqm2t');
    expect(Engine.cleanHostname('Вася'), '');
  });
}
