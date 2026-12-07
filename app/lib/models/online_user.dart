import 'package:flutter/material.dart';

import 'user_session.dart';

enum OnlineUserStatus {
  idle,
  studying,
  gaming,
  offline,
}

extension OnlineUserStatusX on OnlineUserStatus {
  String get label => switch (this) {
        OnlineUserStatus.idle => '空闲',
        OnlineUserStatus.studying => '学习中',
        OnlineUserStatus.gaming => '游戏中',
        OnlineUserStatus.offline => '离线',
      };

  String get inviteBlockHint => switch (this) {
        OnlineUserStatus.studying => '对方正在学习中',
        OnlineUserStatus.gaming => '对方正在游戏中',
        OnlineUserStatus.offline => '对方不在线',
        OnlineUserStatus.idle => '',
      };

  bool get canInvite => this == OnlineUserStatus.idle;

  bool get isOnline => this != OnlineUserStatus.offline;

  /// 状态点 / 标签色
  Color get accentColor => switch (this) {
        OnlineUserStatus.idle => const Color(0xFF4EBEB2),
        OnlineUserStatus.studying => const Color(0xFF5B84EA),
        OnlineUserStatus.gaming => const Color(0xFFF0A85C),
        OnlineUserStatus.offline => const Color(0xFF9AA0AE),
      };

  int get sortRank => switch (this) {
        OnlineUserStatus.idle => 0,
        OnlineUserStatus.studying => 1,
        OnlineUserStatus.gaming => 2,
        OnlineUserStatus.offline => 3,
      };
}

class OnlineUser {
  const OnlineUser({
    required this.id,
    required this.displayName,
    required this.avatarId,
    required this.status,
    this.role = UserRole.student,
    this.avatarUrl,
    this.username = '',
    this.points = 0,
    this.className,
  });

  final String id;
  final String displayName;
  final String avatarId;
  final String? avatarUrl;
  final OnlineUserStatus status;
  final UserRole role;
  final String username;
  final int points;
  final String? className;

  bool get isStudent => role == UserRole.student;

  OnlineUser copyWith({
    OnlineUserStatus? status,
    UserRole? role,
    int? points,
    String? className,
  }) {
    return OnlineUser(
      id: id,
      displayName: displayName,
      avatarId: avatarId,
      avatarUrl: avatarUrl,
      status: status ?? this.status,
      role: role ?? this.role,
      username: username,
      points: points ?? this.points,
      className: className ?? this.className,
    );
  }
}

class RoomMember {
  const RoomMember({
    required this.id,
    required this.displayName,
    required this.avatarId,
    required this.isHost,
    this.isLocal = false,
    this.avatarPath,
    this.avatarUrl,
    this.seatIndex = 0,
  });

  final String id;
  final String displayName;
  final String avatarId;
  final bool isHost;
  final bool isLocal;
  final String? avatarPath;
  final String? avatarUrl;
  /// 房间席位 0-3，对应四色飞船
  final int seatIndex;
}
