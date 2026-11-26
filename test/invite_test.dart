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

  test('имя устройства', () {
    expect(Engine.cleanHostname('Vasya PC!'), 'vasya-pc');
    expect(Engine.cleanHostname('--DESKTOP-87LQM2T--'), 'desktop-87lqm2t');
    expect(Engine.cleanHostname('Вася'), '');
  });
}
