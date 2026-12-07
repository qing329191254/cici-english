import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/online_user.dart';
import 'auth_service.dart';

class PresenceService {
  PresenceService._();
  static final PresenceService instance = PresenceService._();

  final AuthService _auth = AuthService();
  Timer? _timer;
  OnlineUserStatus _status = OnlineUserStatus.idle;

  OnlineUserStatus get status => _status;

  Future<void> start({OnlineUserStatus status = OnlineUserStatus.idle}) async {
    _status = status;
    await heartbeat(status);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 25), (_) {
      heartbeat(_status);
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> setStatus(OnlineUserStatus status) async {
    // 业务态不用 offline；离线走 markOfflineAndStop（登出）
    if (status == OnlineUserStatus.offline) {
      _status = OnlineUserStatus.idle;
    } else {
      _status = status;
    }
    await heartbeat(_status);
  }

  /// 登出前调用：停心跳并主动报离线（需仍持有有效 token）。
  Future<void> markOfflineAndStop() async {
    stop();
    _status = OnlineUserStatus.offline;
    await heartbeat(OnlineUserStatus.offline);
  }

  Future<void> heartbeat(OnlineUserStatus status) async {
    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) return;
      await http
          .post(
            ApiConfig.uri('/presence/heartbeat'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'status': status.name}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }
}
