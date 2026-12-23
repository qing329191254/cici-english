import 'package:cici_english_app/services/session_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('后端给出的下线原因原样提示', () {
    expect(
      SessionGuard.messageForDetail('账号已在其他设备登录，请重新登录'),
      '账号已在其他设备登录，请重新登录',
    );
    expect(
      SessionGuard.messageForDetail('密码已被重置，请用新密码重新登录'),
      '密码已被重置，请用新密码重新登录',
    );
    expect(
      SessionGuard.messageForDetail('密码已修改，请用新密码重新登录'),
      '密码已修改，请用新密码重新登录',
    );
    expect(SessionGuard.messageForDetail(null), '登录已失效，请重新登录');
  });

  test('被运营重置密码后清掉登录态并推出重置提示', () async {
    SharedPreferences.setMockInitialValues({
      'auth_username': '19981234567',
      'auth_token': 'old-token',
    });

    await SessionGuard.onUnauthorized(detail: '密码已被重置，请用新密码重新登录');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_token'), isNull);
    expect(prefs.getString('auth_username'), isNull);
    expect(SessionGuard.kickMessage.value, '密码已被重置，请用新密码重新登录');
    SessionGuard.clearKickMessage();
  });
}
