import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/online_user.dart';
import '../models/user_session.dart';
import 'account_scope.dart';
import 'auth_service.dart';

class UserDirectoryService {
  UserDirectoryService._();
  static final UserDirectoryService instance = UserDirectoryService._();

  final AuthService _auth = AuthService();

  List<OnlineUser>? _cache;
  String? _cacheOwner;

  /// 当前账号上次拉到的名册；换号后为 null。
  List<OnlineUser>? get cachedDirectory {
    final owner = AccountScope.owner;
    return owner != null && owner == _cacheOwner ? _cache : null;
  }

  void resetLocalState() {
    _cache = null;
    _cacheOwner = null;
  }

  Future<List<OnlineUser>> fetchDirectory() async {
    final owner = AccountScope.owner;
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw Exception('请先登录');
    }
    final response = await http
        .get(
          ApiConfig.uri('/users/directory'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('用户列表加载失败');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    final out = <OnlineUser>[];
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id'];
      final nickname = (item['nickname'] as String?)?.trim() ?? '';
      if (id == null || nickname.isEmpty) continue;
      final roleRaw = (item['role'] as String?)?.trim() ?? 'student';
      final statusRaw = (item['status'] as String?)?.trim() ?? 'offline';
      final avatarUrl = (item['avatar_url'] as String?)?.trim();
      final username = (item['username'] as String?)?.trim() ?? '';
      final className = (item['class_name'] as String?)?.trim();
      out.add(
        OnlineUser(
          id: id.toString(),
          displayName: nickname,
          avatarId: (item['avatar_id'] as String?)?.trim().isNotEmpty == true
              ? (item['avatar_id'] as String).trim()
              : 'face_blue',
          avatarUrl:
              avatarUrl != null && avatarUrl.isNotEmpty ? avatarUrl : null,
          status: _parseStatus(statusRaw),
          role: roleRaw == 'teacher' ? UserRole.teacher : UserRole.student,
          username: username,
          points: (item['points'] as num?)?.toInt() ?? 0,
          className: className != null && className.isNotEmpty ? className : null,
        ),
      );
    }
    if (owner != null && owner == AccountScope.owner) {
      _cache = List.unmodifiable(out);
      _cacheOwner = owner;
    }
    return out;
  }

  static OnlineUserStatus _parseStatus(String raw) {
    return switch (raw) {
      'idle' => OnlineUserStatus.idle,
      'studying' => OnlineUserStatus.studying,
      'gaming' => OnlineUserStatus.gaming,
      _ => OnlineUserStatus.offline,
    };
  }
}
