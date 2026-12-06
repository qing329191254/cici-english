enum UserRole { student, teacher }

class UserSession {
  const UserSession({
    required this.username,
    required this.role,
    required this.token,
    this.nickname,
    this.avatarId,
    this.avatarPath,
    this.avatarUrl,
    this.className,
    this.age,
    this.points = 0,
    this.serverUserId,
  });

  final String username;
  final UserRole role;
  final String token;
  final String? nickname;
  final String? avatarId;
  /// 本地自定义头像文件路径（拍照 / 相册）；有值时优先于预设
  final String? avatarPath;
  /// 服务端自定义头像签名 URL（OSS）
  final String? avatarUrl;
  /// 班级，可选，默认空
  final String? className;
  /// 年龄，可选
  final int? age;
  /// 服务端积分余额（来自 login /auth/me）
  final int points;
  /// 服务端用户主键；缺省时回退本地派生 ID
  final int? serverUserId;

  String get roleLabel => role == UserRole.teacher ? '老师' : '学生';

  /// 对外展示的用户 ID：仅服务端 id；未同步时显示占位。
  String get userId {
    if (serverUserId != null) {
      return serverUserId!.toString().padLeft(8, '0');
    }
    return '未同步';
  }

  bool get hasCustomAvatar =>
      (avatarUrl != null && avatarUrl!.trim().isNotEmpty) ||
      (avatarPath != null && avatarPath!.trim().isNotEmpty);

  /// 脱敏展示：11 位手机号打码，短号原样显示
  String get maskedPhone {
    final digits = username.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11) {
      return '${digits.substring(0, 3)}****${digits.substring(7)}';
    }
    return username;
  }

  /// 对外展示名：只用昵称，绝不回退成手机号
  String get displayName {
    if (nickname != null && nickname!.trim().isNotEmpty) {
      return nickname!.trim();
    }
    return defaultNickname(role);
  }

  UserSession copyWith({
    String? username,
    UserRole? role,
    String? token,
    String? nickname,
    String? avatarId,
    String? avatarPath,
    bool clearAvatarPath = false,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? className,
    bool clearClassName = false,
    int? age,
    bool clearAge = false,
    int? points,
    int? serverUserId,
    bool clearServerUserId = false,
  }) {
    return UserSession(
      username: username ?? this.username,
      role: role ?? this.role,
      token: token ?? this.token,
      nickname: nickname ?? this.nickname,
      avatarId: avatarId ?? this.avatarId,
      avatarPath: clearAvatarPath ? null : (avatarPath ?? this.avatarPath),
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      className: clearClassName ? null : (className ?? this.className),
      age: clearAge ? null : (age ?? this.age),
      points: points ?? this.points,
      serverUserId: clearServerUserId
          ? null
          : (serverUserId ?? this.serverUserId),
    );
  }

  Map<String, String> toStorage() => {
        'username': username,
        'role': role.name,
        'token': token,
        'nickname': ?nickname,
        'avatarId': ?avatarId,
        'avatarPath': ?avatarPath,
        'avatarUrl': ?avatarUrl,
        'className': ?className,
        if (age != null) 'age': '$age',
        'points': '$points',
        if (serverUserId != null) 'serverUserId': '$serverUserId',
      };

  factory UserSession.fromStorage(Map<String, String> data) {
    final roleName = data['role'] ?? 'student';
    final ageRaw = data['age'];
    final age = ageRaw == null ? null : int.tryParse(ageRaw);
    final points = int.tryParse(data['points'] ?? '') ?? 0;
    final serverUserId = int.tryParse(data['serverUserId'] ?? '');
    return UserSession(
      username: data['username'] ?? '',
      role: roleName == UserRole.teacher.name ? UserRole.teacher : UserRole.student,
      token: data['token'] ?? '',
      nickname: data['nickname'],
      avatarId: data['avatarId'],
      avatarPath: data['avatarPath'],
      avatarUrl: data['avatarUrl'],
      className: data['className'],
      age: age,
      points: points,
      serverUserId: serverUserId,
    );
  }

  static String defaultNickname(UserRole role) =>
      role == UserRole.teacher ? 'Cici 老师' : 'Cici 同学';
}
