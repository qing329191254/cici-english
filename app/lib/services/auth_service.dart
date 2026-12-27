import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/avatar_preset.dart';
import '../models/user_session.dart';
import 'account_scope.dart';
import 'api_http.dart';
import 'session_guard.dart';

/// 登录服务：请求后端 JWT，并本地持久化会话。
class AuthService {
  static const _keyUsername = 'auth_username';
  static const _keyRole = 'auth_role';
  static const _keyToken = 'auth_token';
  static const _keyNickname = 'auth_nickname';
  static const _keyAvatarId = 'auth_avatar_id';
  static const _keyAvatarPath = 'auth_avatar_path';
  static const _keyAvatarUrl = 'auth_avatar_url';
  static const _keyClassName = 'auth_class_name';
  static const _keyAge = 'auth_age';
  static const _keyPoints = 'auth_points';
  static const _keyServerUserId = 'auth_server_user_id';

  Future<UserSession> login({
    required String username,
    required String password,
  }) async {
    final user = username.trim();
    final pass = password.trim();

    if (user.isEmpty || pass.isEmpty) {
      throw AuthException('请输入手机号和密码');
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'username': user, 'password': pass}),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      throw AuthException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AuthException('手机号或密码错误');
    }
    if (response.statusCode == 403) {
      throw AuthException('账号已禁用');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthException('登录失败（${response.statusCode}）');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final roleName = (data['role'] as String? ?? 'student').toLowerCase();
    final role = roleName == UserRole.teacher.name
        ? UserRole.teacher
        : UserRole.student;

    final defaultAvatar =
        role == UserRole.teacher ? 'face_school' : avatarPresets.first.id;
    final token = data['access_token'] as String? ?? '';
    if (token.isEmpty) {
      throw AuthException('登录失败：未返回令牌');
    }

    final loginClass = (data['class_name'] as String?)?.trim();
    final loginAge = data['age'] as num?;
    final avatarFields = _avatarFieldsFromJson(data, defaultAvatar);
    var session = UserSession(
      username: user,
      role: role,
      token: token,
      nickname: (data['nickname'] as String?)?.trim().isNotEmpty == true
          ? data['nickname'] as String
          : UserSession.defaultNickname(role),
      avatarId: avatarFields.$1,
      avatarUrl: avatarFields.$2,
      className: loginClass?.isNotEmpty == true ? loginClass : null,
      age: loginAge?.toInt(),
      points: (data['points'] as num?)?.toInt() ?? 0,
      serverUserId: (data['user_id'] as num?)?.toInt(),
    );
    // 拉完整资料（班级等），失败仍用登录返回字段
    session = await fetchMe(session) ?? session;
    await saveSession(session);
    return session;
  }

  /// 用 /auth/me 刷新积分、昵称、班级、用户 id；失败返回 null。
  Future<UserSession?> fetchMe(UserSession session) async {
    if (session.token.isEmpty) return null;
    try {
      final response = await apiGet(session.token, ApiConfig.uri('/auth/me'));
      if (response.statusCode == 401) return null;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final nickname = (data['nickname'] as String?)?.trim();
      final className = (data['class_name'] as String?)?.trim();
      final ageRaw = data['age'];
      final age = ageRaw is num ? ageRaw.toInt() : session.age;
      final defaultAvatar = session.role == UserRole.teacher
          ? 'face_school'
          : avatarPresets.first.id;
      final avatarFields = _avatarFieldsFromJson(data, defaultAvatar);
      return session.copyWith(
        nickname: (nickname != null && nickname.isNotEmpty)
            ? nickname
            : session.nickname,
        className: className,
        clearClassName: className == null || className.isEmpty,
        age: age,
        clearAge: ageRaw == null,
        points: (data['points'] as num?)?.toInt() ?? session.points,
        serverUserId: (data['id'] as num?)?.toInt() ?? session.serverUserId,
        avatarId: avatarFields.$1,
        avatarUrl: avatarFields.$2,
        clearAvatarUrl: avatarFields.$2 == null,
      );
    } catch (_) {
      return null;
    }
  }

  (String, String?) _avatarFieldsFromJson(
    Map<String, dynamic> data,
    String defaultAvatar,
  ) {
    final preset = (data['avatar_preset'] as String?)?.trim();
    final avatarId =
        preset != null && preset.isNotEmpty ? preset : defaultAvatar;
    final url = (data['avatar_url'] as String?)?.trim();
    final avatarUrl = url != null && url.isNotEmpty ? url : null;
    return (avatarId, avatarUrl);
  }

  UserSession _sessionFromUserOut(
    UserSession session,
    Map<String, dynamic> data,
  ) {
    final defaultAvatar = session.role == UserRole.teacher
        ? 'face_school'
        : avatarPresets.first.id;
    final avatarFields = _avatarFieldsFromJson(data, defaultAvatar);
    final nickname = (data['nickname'] as String?)?.trim();
    return session.copyWith(
      nickname: (nickname != null && nickname.isNotEmpty)
          ? nickname
          : session.nickname,
      avatarId: avatarFields.$1,
      avatarUrl: avatarFields.$2,
      clearAvatarUrl: avatarFields.$2 == null,
      clearAvatarPath: avatarFields.$2 != null,
      points: (data['points'] as num?)?.toInt() ?? session.points,
      serverUserId: (data['id'] as num?)?.toInt() ?? session.serverUserId,
    );
  }

  Future<UserSession> uploadAvatar(UserSession session, String filePath) async {
    final path = filePath.trim();
    if (path.isEmpty || !File(path).existsSync()) {
      throw AuthException('头像文件无效');
    }
    if (session.token.isEmpty) {
      throw AuthException('请先登录');
    }
    final response = await apiMultipart(
      session.token,
      ApiConfig.uri('/auth/avatar'),
      fileField: 'file',
      filePath: path,
    );
    if (response.statusCode == 401) {
      throw AuthException(SessionGuard.messageForDetail(parseApiDetail(response)));
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final updated = _sessionFromUserOut(session, data);
    await saveSession(updated);
    return updated;
  }

  Future<UserSession> clearAvatar(UserSession session) async {
    if (session.token.isEmpty) {
      throw AuthException('请先登录');
    }
    final response = await apiDelete(session.token, ApiConfig.uri('/auth/avatar'));
    if (response.statusCode == 401) {
      throw AuthException(SessionGuard.messageForDetail(parseApiDetail(response)));
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final updated = _sessionFromUserOut(session, data);
    await saveSession(updated);
    return updated;
  }

  /// 仅读本地缓存，不打网。启动门禁应立刻放行，再用 [refreshSession]。
  Future<UserSession?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString(_keyUsername);
    final role = prefs.getString(_keyRole);
    final token = prefs.getString(_keyToken);
    if (username == null ||
        username.isEmpty ||
        role == null ||
        token == null ||
        token.isEmpty) {
      return null;
    }
    final parsedRole =
        role == UserRole.teacher.name ? UserRole.teacher : UserRole.student;
    var nickname = prefs.getString(_keyNickname);
    if (nickname == null ||
        nickname.isEmpty ||
        nickname == username ||
        nickname.contains(username) ||
        RegExp(r'1\d{10}').hasMatch(nickname)) {
      nickname = UserSession.defaultNickname(parsedRole);
      await prefs.setString(_keyNickname, nickname);
    }
    final avatarId = prefs.getString(_keyAvatarId) ??
        (parsedRole == UserRole.teacher ? 'face_school' : avatarPresets.first.id);
    if (prefs.getString(_keyAvatarId) == null) {
      await prefs.setString(_keyAvatarId, avatarId);
    }
    final avatarPath = prefs.getString(_keyAvatarPath);
    final avatarUrl = prefs.getString(_keyAvatarUrl);
    final className = prefs.getString(_keyClassName);
    final age = prefs.getInt(_keyAge);
    final points = prefs.getInt(_keyPoints) ?? 0;
    final serverUserId = prefs.getInt(_keyServerUserId);

    return UserSession.fromStorage({
      'username': username,
      'role': role,
      'token': token,
      'nickname': nickname,
      'avatarId': avatarId,
      if (avatarPath != null && avatarPath.isNotEmpty) 'avatarPath': avatarPath,
      if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
      if (className != null && className.isNotEmpty) 'className': className,
      if (age != null) 'age': '$age',
      'points': '$points',
      if (serverUserId != null) 'serverUserId': '$serverUserId',
    });
  }

  /// 后台拉 `/auth/me` 刷新资料。
  /// 401 时 SessionGuard 已清 token，返回 null；网络失败则保留本地会话。
  Future<UserSession?> refreshSession(UserSession session) async {
    final refreshed = await fetchMe(session);
    if (refreshed != null) {
      await saveSession(refreshed);
      return refreshed;
    }
    final prefs = await SharedPreferences.getInstance();
    final tokenAfter = prefs.getString(_keyToken);
    if (tokenAfter == null || tokenAfter.isEmpty) {
      return null;
    }
    return session;
  }

  Future<void> saveSession(UserSession session) async {
    final prefs = await SharedPreferences.getInstance();
    final data = session.toStorage();
    await prefs.setString(_keyUsername, data['username']!);
    await prefs.setString(_keyRole, data['role']!);
    await prefs.setString(_keyToken, data['token']!);
    if (data['nickname'] != null) {
      await prefs.setString(_keyNickname, data['nickname']!);
    } else {
      await prefs.remove(_keyNickname);
    }
    if (data['avatarId'] != null) {
      await prefs.setString(_keyAvatarId, data['avatarId']!);
    } else {
      await prefs.remove(_keyAvatarId);
    }
    if (data['avatarPath'] != null) {
      await prefs.setString(_keyAvatarPath, data['avatarPath']!);
    } else {
      await prefs.remove(_keyAvatarPath);
    }
    if (data['avatarUrl'] != null) {
      await prefs.setString(_keyAvatarUrl, data['avatarUrl']!);
    } else {
      await prefs.remove(_keyAvatarUrl);
    }
    if (data['className'] != null) {
      await prefs.setString(_keyClassName, data['className']!);
    } else {
      await prefs.remove(_keyClassName);
    }
    if (session.age != null) {
      await prefs.setInt(_keyAge, session.age!);
    } else {
      await prefs.remove(_keyAge);
    }
    await prefs.setInt(_keyPoints, session.points);
    if (session.serverUserId != null) {
      await prefs.setInt(_keyServerUserId, session.serverUserId!);
    } else {
      await prefs.remove(_keyServerUserId);
    }
  }

  Future<UserSession> updateProfile(
    UserSession session, {
    String? nickname,
    String? avatarId,
    String? avatarPath,
    bool clearAvatarPath = false,
    String? className,
    bool clearClassName = false,
    int? age,
    bool clearAge = false,
  }) async {
    final nextNickname = nickname == null
        ? session.nickname
        : (nickname.trim().isEmpty
            ? UserSession.defaultNickname(session.role)
            : nickname.trim());
    final nextClass = clearClassName
        ? null
        : (className == null
            ? session.className
            : (className.trim().isEmpty ? null : className.trim()));
    final nextAge = clearAge ? null : (age ?? session.age);
    final nextAvatarId = avatarId ?? session.avatarId;

    final profileTouched = nickname != null ||
        className != null ||
        clearClassName ||
        age != null ||
        clearAge;
    final avatarPresetTouched = avatarId != null;
    final clearServerAvatar =
        clearAvatarPath || (avatarId != null && session.hasCustomAvatar);

    if ((profileTouched || avatarPresetTouched || clearServerAvatar) &&
        session.token.isNotEmpty) {
      final patch = <String, dynamic>{};
      if (nickname != null) {
        patch['nickname'] = nextNickname;
      }
      if (clearClassName) {
        patch['class_name'] = null;
      } else if (className != null) {
        patch['class_name'] = nextClass;
      }
      if (clearAge) {
        patch['age'] = null;
      } else if (age != null) {
        patch['age'] = nextAge;
      }
      if (avatarPresetTouched) {
        patch['avatar_preset'] = nextAvatarId;
      }
      if (clearServerAvatar) {
        patch['clear_avatar'] = true;
      }
      if (patch.isNotEmpty) {
        try {
          final response = await http
              .patch(
                ApiConfig.uri('/auth/me'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer ${session.token}',
                },
                body: jsonEncode(patch),
              )
              .timeout(const Duration(seconds: 12));
          if (response.statusCode == 401) {
            await SessionGuard.onUnauthorized(
              detail: parseApiDetail(response),
              requestToken: session.token,
            );
            throw AuthException(SessionGuard.messageForDetail(parseApiDetail(response)));
          }
          if (response.statusCode < 200 || response.statusCode >= 300) {
            var message = '资料同步失败（${response.statusCode}）';
            try {
              final data = jsonDecode(response.body);
              if (data is Map && data['detail'] is String) {
                message = data['detail'] as String;
              }
            } catch (_) {}
            throw AuthException(message);
          }
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final synced = _sessionFromUserOut(
            session.copyWith(
              nickname: nextNickname,
              className: nextClass,
              age: nextAge,
            ),
            data,
          );
          await saveSession(synced);
          return synced;
        } catch (e) {
          if (e is AuthException) rethrow;
          throw AuthException('无法连接服务器，请检查网络');
        }
      }
    }

    final resolved = UserSession(
      username: session.username,
      role: session.role,
      token: session.token,
      nickname: nextNickname,
      avatarId: nextAvatarId,
      avatarPath: clearAvatarPath ? null : (avatarPath ?? session.avatarPath),
      avatarUrl: clearServerAvatar ? null : session.avatarUrl,
      className: nextClass,
      age: nextAge,
      points: session.points,
      serverUserId: session.serverUserId,
    );
    await saveSession(resolved);
    return resolved;
  }

  Future<void> changePassword({
    required String token,
    required String oldPassword,
    required String newPassword,
  }) async {
    final oldPass = oldPassword.trim();
    final newPass = newPassword.trim();
    if (oldPass.isEmpty || newPass.isEmpty) {
      throw AuthException('请填写完整密码');
    }
    if (newPass.length < 4) {
      throw AuthException('新密码至少 4 位');
    }

    late final http.Response response;
    try {
      response = await apiPost(
        token,
        ApiConfig.uri('/auth/change-password'),
        body: {
          'old_password': oldPass,
          'new_password': newPass,
        },
      );
    } on ApiHttpException catch (e) {
      throw AuthException(e.message);
    } catch (_) {
      throw AuthException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AuthException(SessionGuard.messageForDetail(parseApiDetail(response)));
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    String message = '修改失败（${response.statusCode}）';
    try {
      final data = jsonDecode(response.body);
      if (data is Map && data['detail'] is String) {
        message = data['detail'] as String;
      }
    } catch (_) {}
    throw AuthException(message);
  }

  Future<void> deleteAccount({
    required String token,
    required String password,
  }) async {
    final pass = password.trim();
    if (pass.isEmpty) {
      throw AuthException('请输入登录密码');
    }

    late final http.Response response;
    try {
      response = await apiPost(
        token,
        ApiConfig.uri('/auth/delete-account'),
        body: {'password': pass},
      );
    } on ApiHttpException catch (e) {
      throw AuthException(e.message);
    } catch (_) {
      throw AuthException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AuthException(SessionGuard.messageForDetail(parseApiDetail(response)));
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final owner = AccountScope.owner;
      if (owner != null) await AccountScope.purge(owner);
      await logout();
      return;
    }

    String message = '注销失败（${response.statusCode}）';
    try {
      final data = jsonDecode(response.body);
      if (data is Map && data['detail'] is String) {
        message = data['detail'] as String;
      }
    } catch (_) {}
    throw AuthException(message);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUsername);
    await prefs.remove(_keyRole);
    await prefs.remove(_keyToken);
    await prefs.remove(_keyNickname);
    await prefs.remove(_keyAvatarId);
    await prefs.remove(_keyAvatarPath);
    await prefs.remove(_keyAvatarUrl);
    await prefs.remove(_keyClassName);
    await prefs.remove(_keyAge);
    await prefs.remove(_keyPoints);
    await prefs.remove(_keyServerUserId);
  }
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}