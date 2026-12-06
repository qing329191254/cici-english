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
    if (status == OnlineUserStatus.offline) {
      _status = OnlineUserStatus.idle;
    } else {
      _status = status;
    }
    await heartbeat(_status);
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
