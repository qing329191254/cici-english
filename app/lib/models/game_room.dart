import 'online_user.dart';

class GameWordSnap {
  const GameWordSnap({
    required this.id,
    required this.en,
    required this.zh,
    this.kind = 'word',
  });

  final String id;
  final String en;
  final String zh;
  final String kind;

  factory GameWordSnap.fromJson(Map<String, dynamic> json) {
    return GameWordSnap(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : '${json['en']}',
      en: (json['en'] as String?)?.trim() ?? '',
      zh: (json['zh'] as String?)?.trim() ?? '',
      kind: (json['kind'] as String?)?.trim().isNotEmpty == true
          ? (json['kind'] as String).trim()
          : 'word',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'en': en,
        'zh': zh,
        'kind': kind,
      };
}

class GameRoomMember {
  const GameRoomMember({
    required this.userId,
    required this.nickname,
    required this.avatarId,
    required this.isHost,
    required this.seatIndex,
    this.avatarUrl,
  });

  final int userId;
  final String nickname;
  final String avatarId;
  final String? avatarUrl;
  final bool isHost;
  final int seatIndex;

  factory GameRoomMember.fromJson(Map<String, dynamic> json) {
    return GameRoomMember(
      userId: json['user_id'] as int,
      nickname: (json['nickname'] as String?)?.trim() ?? '',
      avatarId: (json['avatar_id'] as String?)?.trim() ?? 'face_blue',
      avatarUrl: (json['avatar_url'] as String?)?.trim(),
      isHost: json['is_host'] as bool? ?? false,
      seatIndex: json['seat_index'] as int? ?? 0,
    );
  }

  RoomMember toRoomMember({
    required int localUserId,
    String? localAvatarUrl,
    String? localAvatarPath,
  }) {
    final local = userId == localUserId;
    return RoomMember(
      id: userId.toString(),
      displayName: nickname,
      avatarId: avatarId,
      avatarUrl: local
          ? (localAvatarUrl?.trim().isNotEmpty == true
              ? localAvatarUrl
              : avatarUrl)
          : avatarUrl,
      avatarPath: local ? localAvatarPath : null,
      isHost: isHost,
      isLocal: local,
      seatIndex: seatIndex,
    );
  }
}

class GameRoomSnapshot {
  const GameRoomSnapshot({
    required this.id,
    required this.hostId,
    required this.gameKey,
    required this.title,
    required this.wordSetTitle,
    required this.status,
    required this.seed,
    required this.words,
    required this.members,
    this.blastRoundSeconds = 60,
  });

  final String id;
  final int hostId;
  final String gameKey;
  final String title;
  final String wordSetTitle;
  final String status;
  final int seed;
  final List<GameWordSnap> words;
  final List<GameRoomMember> members;
  final int blastRoundSeconds;

  factory GameRoomSnapshot.fromJson(Map<String, dynamic> json) {
    final wordsRaw = json['words'];
    final membersRaw = json['members'];
    return GameRoomSnapshot(
      id: (json['id'] as String?) ?? '',
      hostId: json['host_id'] as int? ?? 0,
      gameKey: (json['game_key'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      wordSetTitle: (json['word_set_title'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'lobby',
      seed: json['seed'] as int? ?? 0,
      words: wordsRaw is List
          ? wordsRaw
              .whereType<Map<String, dynamic>>()
              .map(GameWordSnap.fromJson)
              .toList()
          : const [],
      members: membersRaw is List
          ? membersRaw
              .whereType<Map<String, dynamic>>()
              .map(GameRoomMember.fromJson)
              .toList()
          : const [],
      blastRoundSeconds: json['blast_round_seconds'] as int? ?? 60,
    );
  }
}
