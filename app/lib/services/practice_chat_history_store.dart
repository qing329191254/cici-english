import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scope.dart';

/// 本地练习对话：按账号留下最近几场；给模型的上下文另在聊天页截断，不依赖本存储。
class PracticeChatHistoryStore {
  PracticeChatHistoryStore._();
  static final PracticeChatHistoryStore instance = PracticeChatHistoryStore._();

  static const _baseKey = 'practice_chat_sessions_v1';
  static const maxSessions = 20;
  /// 发给模型时最多带最近多少条消息（含开场）
  static const contextMessageLimit = 16;

  String get _prefsKey => AccountScope.key(_baseKey);

  Future<List<PracticeChatSessionRecord>> list() async {
    final prefs = await SharedPreferences.getInstance();
    await AccountScope.dropLegacy(prefs, const [_baseKey]);
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = <PracticeChatSessionRecord>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          list.add(PracticeChatSessionRecord.fromJson(item));
        } else if (item is Map) {
          list.add(
            PracticeChatSessionRecord.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
      list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsert(PracticeChatSessionRecord session) async {
    // 开场白也要落盘，否则退出再进会丢「当前这场」
    if (session.messages.isEmpty) return;
    final key = _prefsKey;
    final prefs = await SharedPreferences.getInstance();
    final current = await list();
    final next = <PracticeChatSessionRecord>[
      session,
      ...current.where((s) => s.id != session.id),
    ];
    if (next.length > maxSessions) {
      next.removeRange(maxSessions, next.length);
    }
    await prefs.setString(
      key,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  /// 同一话题（+词集）最近一场，用于退出后再进继续聊。
  Future<PracticeChatSessionRecord?> latestFor({
    required String topicId,
    String? wordSetId,
  }) async {
    final wantSet = wordSetId ?? '';
    final all = await list();
    for (final s in all) {
      if (s.topicId != topicId) continue;
      if ((s.wordSetId ?? '') != wantSet) continue;
      if (s.messages.isEmpty) continue;
      return s;
    }
    return null;
  }

  /// 「最近练习」列表：至少有过用户发言。
  Future<List<PracticeChatSessionRecord>> listRecent() async {
    final all = await list();
    return all.where((s) => s.hasLearnerTurn).toList();
  }

  Future<void> remove(String id) async {
    final key = _prefsKey;
    final prefs = await SharedPreferences.getInstance();
    final current = await list();
    final next = current.where((s) => s.id != id).toList();
    await prefs.setString(
      key,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clear() async {
    final key = _prefsKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

class PracticeChatMessageRecord {
  const PracticeChatMessageRecord({
    required this.role,
    required this.text,
  });

  /// learner | coach
  final String role;
  final String text;

  Map<String, dynamic> toJson() => {'role': role, 'text': text};

  factory PracticeChatMessageRecord.fromJson(Map<String, dynamic> json) {
    return PracticeChatMessageRecord(
      role: (json['role'] as String?)?.trim() ?? 'coach',
      text: (json['text'] as String?) ?? '',
    );
  }
}

class PracticeChatSessionRecord {
  const PracticeChatSessionRecord({
    required this.id,
    required this.topicId,
    required this.topicTitle,
    required this.updatedAtMs,
    required this.messages,
    this.wordSetId,
    this.wordSetTitle,
    this.turn = 0,
    this.focusWordEn,
    this.coveredWords = const [],
    this.sessionPackEns = const [],
    this.focusIdleTurns = 0,
  });

  final String id;
  final String topicId;
  final String topicTitle;
  final String? wordSetId;
  final String? wordSetTitle;
  final int updatedAtMs;
  final int turn;
  final String? focusWordEn;
  final List<String> coveredWords;
  /// 本场词包（英文），带着词集聊用。
  final List<String> sessionPackEns;
  /// 当前目标词连续未使用的学员回合数。
  final int focusIdleTurns;
  final List<PracticeChatMessageRecord> messages;

  bool get hasLearnerTurn =>
      messages.any((m) => m.role == 'learner' && m.text.trim().isNotEmpty);

  String get preview {
    for (var i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (m.role == 'learner' && m.text.trim().isNotEmpty) {
        return m.text.trim();
      }
    }
    return topicTitle;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'topicId': topicId,
        'topicTitle': topicTitle,
        'wordSetId': wordSetId,
        'wordSetTitle': wordSetTitle,
        'updatedAtMs': updatedAtMs,
        'turn': turn,
        'focusWordEn': focusWordEn,
        'coveredWords': coveredWords,
        'sessionPackEns': sessionPackEns,
        'focusIdleTurns': focusIdleTurns,
        'messages': messages.map((e) => e.toJson()).toList(),
      };

  factory PracticeChatSessionRecord.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'];
    final messages = <PracticeChatMessageRecord>[];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        if (item is Map<String, dynamic>) {
          messages.add(PracticeChatMessageRecord.fromJson(item));
        } else if (item is Map) {
          messages.add(
            PracticeChatMessageRecord.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    final rawCovered = json['coveredWords'];
    final covered = <String>[];
    if (rawCovered is List) {
      for (final item in rawCovered) {
        if (item is String && item.trim().isNotEmpty) covered.add(item);
      }
    }
    final rawPack = json['sessionPackEns'];
    final pack = <String>[];
    if (rawPack is List) {
      for (final item in rawPack) {
        if (item is String && item.trim().isNotEmpty) pack.add(item.trim());
      }
    }
    return PracticeChatSessionRecord(
      id: (json['id'] as String?) ?? '',
      topicId: (json['topicId'] as String?) ?? '',
      topicTitle: (json['topicTitle'] as String?) ?? '练习对话',
      wordSetId: json['wordSetId'] as String?,
      wordSetTitle: json['wordSetTitle'] as String?,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      turn: (json['turn'] as num?)?.toInt() ?? 0,
      focusWordEn: json['focusWordEn'] as String?,
      coveredWords: covered,
      sessionPackEns: pack,
      focusIdleTurns: (json['focusIdleTurns'] as num?)?.toInt() ?? 0,
      messages: messages,
    );
  }
}
