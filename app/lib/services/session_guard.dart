import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局会话失效：401 / 他端登录时清本地并通知 UI 回登录页。
class SessionGuard {
  SessionGuard._();

  static final ValueNotifier<String?> kickMessage = ValueNotifier<String?>(null);

  static bool _handling = false;

  static const _authKeys = <String>[
    'auth_username',
    'auth_role',
    'auth_token',
    'auth_nickname',
    'auth_avatar_id',
    'auth_avatar_path',
    'auth_avatar_url',
    'auth_class_name',
    'auth_age',
    'auth_points',
    'auth_server_user_id',
  ];

  static String messageForDetail(String? detail) {
    final text = (detail ?? '').trim();
    if (text.contains('其他设备')) {
      return text;
    }
    if (text.isEmpty || text == '未登录') {
      return '登录已失效，请重新登录';
    }
    if (text.contains('登录已失效') || text.contains('重新登录')) {
      return text;
    }
    return '账号已在其他设备登录，请重新登录';
  }

  /// 幂等：并发 401 只处理一次。
  /// [requestToken] 不是当前登录的 token 时忽略：退出或重登前发出的请求迟到，
  /// 不能把现在这个号踢下线。
  static Future<void> onUnauthorized({
    String? detail,
    String? requestToken,
  }) async {
    if (_handling) return;
    _handling = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (requestToken != null && prefs.getString('auth_token') != requestToken) {
        return;
      }
      for (final key in _authKeys) {
        await prefs.remove(key);
      }
      kickMessage.value = messageForDetail(detail);
    } finally {
      _handling = false;
    }
  }

  static void clearKickMessage() {
    kickMessage.value = null;
  }
}
