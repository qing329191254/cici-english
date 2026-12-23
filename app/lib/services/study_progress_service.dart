import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scope.dart';
import 'study_api_service.dart';

/// 本地学习进度；跟读分异步上报服务端供口语报告汇总。
enum CardFamiliarity { unknown, fuzzy, known, mastered }

class StudySpeakEvent {
  const StudySpeakEvent({
    required this.wordSetId,
    required this.word,
    required this.score,
    required this.createdAt,
    this.pronunciation,
    this.fluency,
    this.integrity,
  });

  final String wordSetId;
  final String word;
  final int score;
  final int? pronunciation;
  final int? fluency;
  final int? integrity;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'wordSetId': wordSetId,
        'word': word,
        'score': score,
        if (pronunciation != null) 'pronunciation': pronunciation,
        if (fluency != null) 'fluency': fluency,
        if (integrity != null) 'integrity': integrity,
        'createdAt': createdAt.toIso8601String(),
      };

  static StudySpeakEvent? fromJson(Map<String, dynamic> json) {
    final wordSetId = json['wordSetId']?.toString().trim() ?? '';
    final word = json['word']?.toString().trim() ?? '';
    final scoreRaw = json['score'];
    final score = scoreRaw is int
        ? scoreRaw
        : int.tryParse(scoreRaw?.toString() ?? '');
    final createdRaw = json['createdAt']?.toString();
    final createdAt =
        createdRaw == null ? null : DateTime.tryParse(createdRaw);
    if (wordSetId.isEmpty || word.isEmpty || score == null || createdAt == null) {
      return null;
    }
    int? dim(dynamic v) {
      if (v is int) return v.clamp(0, 100);
      return int.tryParse(v?.toString() ?? '')?.clamp(0, 100);
    }

    return StudySpeakEvent(
      wordSetId: wordSetId,
      word: word,
      score: score.clamp(0, 100),
      pronunciation: dim(json['pronunciation']),
      fluency: dim(json['fluency']),
      integrity: dim(json['integrity']),
      createdAt: createdAt,
    );
  }
}

class StudyProgressService {
  StudyProgressService._();
  static final StudyProgressService instance = StudyProgressService._();

  static const _recentKey = 'cici_study_recent_set_ids';
  static const _ratingsKey = 'cici_study_ratings_v1';
  static const _speakScoresKey = 'cici_study_speak_scores_v1';
  static const _wrongCountsKey = 'cici_study_wrong_counts_v1';
  static const _speakEventsKey = 'cici_study_speak_events_v1';
  static const _maxSpeakEvents = 200;

  static const _legacyKeys = [
    _recentKey,
    _ratingsKey,
    _speakScoresKey,
    _wrongCountsKey,
    _speakEventsKey,
  ];

  final Map<String, Map<String, CardFamiliarity>> _bySet = {};
  final Map<String, int> _speakScores = {};
  final Map<String, int> _wrongCounts = {};
  final List<String> _recentSetIds = [];
  final List<StudySpeakEvent> _speakEvents = [];

  var _ready = false;
  Future<void>? _boot;
  Future<void>? _persistProgressJob;
  /// 内存里这份数据属于哪个账号；写盘只写回这个账号。
  String? _loadedOwner;
  /// 每次清空 +1，换号前排队的写盘作废。
  var _generation = 0;

  String _key(String base) => AccountScope.keyFor(base, _loadedOwner);

  bool get isReady => _ready;
  bool get hasRecentSets => _recentSetIds.isNotEmpty;
  /// 首页「最近学习」预览条数（最多 3）。
  int get recentPreviewCount => _recentSetIds.take(3).length;
  List<String> get recentSetIds => List.unmodifiable(_recentSetIds);

  /// 换号后再调用会丢掉上一个账号的内存数据，改读当前账号。
  Future<void> ensureReady() async {
    while (true) {
      final owner = AccountScope.owner;
      if (_ready && _loadedOwner == owner) return;
      final pending = _boot;
      if (pending != null) {
        await pending;
        continue;
      }
      if (_ready) resetLocalState();
      final boot = _load(owner);
      _boot = boot;
      try {
        await boot;
      } finally {
        if (identical(_boot, boot)) _boot = null;
      }
    }
  }

  /// 退出或换号时清空内存；磁盘上各账号的数据保留。
  void resetLocalState() {
    _generation++;
    _bySet.clear();
    _speakScores.clear();
    _wrongCounts.clear();
    _recentSetIds.clear();
    _speakEvents.clear();
    _ready = false;
    _loadedOwner = null;
  }

  Future<void> _load(String? owner) async {
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    await AccountScope.dropLegacy(prefs, _legacyKeys);
    if (generation != _generation) return;
    String? read(String base) => prefs.getString(AccountScope.keyFor(base, owner));

    final raw = prefs.getStringList(AccountScope.keyFor(_recentKey, owner)) ??
        const <String>[];
    _recentSetIds
      ..clear()
      ..addAll(raw.map((e) => e.trim()).where((e) => e.isNotEmpty));

    _bySet
      ..clear()
      ..addAll(_decodeRatings(read(_ratingsKey)));
    _speakScores
      ..clear()
      ..addAll(_decodeIntMap(read(_speakScoresKey)));
    _wrongCounts
      ..clear()
      ..addAll(_decodeIntMap(read(_wrongCountsKey)));
    _speakEvents
      ..clear()
      ..addAll(_decodeSpeakEvents(read(_speakEventsKey)));

    _loadedOwner = owner;
    _ready = true;
  }

  Future<void> _persistRecent() async {
    final key = _key(_recentKey);
    final ids = List<String>.from(_recentSetIds);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, ids);
  }

  void _schedulePersistProgress() {
    _persistProgressJob ??= _flushProgress(_generation).whenComplete(() {
      _persistProgressJob = null;
    });
  }

  Future<void> _flushProgress(int generation) async {
    // 合并同帧多次写入，避免卡顿。
    await Future<void>.delayed(Duration.zero);
    if (generation != _generation) return;
    final ratingsKey = _key(_ratingsKey);
    final speakScoresKey = _key(_speakScoresKey);
    final wrongCountsKey = _key(_wrongCountsKey);
    final speakEventsKey = _key(_speakEventsKey);
    final ratings = jsonEncode(_encodeRatings(_bySet));
    final speakScores = jsonEncode(_speakScores);
    final wrongCounts = jsonEncode(_wrongCounts);
    final speakEvents = jsonEncode(_speakEvents.map((e) => e.toJson()).toList());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(ratingsKey, ratings);
    await prefs.setString(speakScoresKey, speakScores);
    await prefs.setString(wrongCountsKey, wrongCounts);
    await prefs.setString(speakEventsKey, speakEvents);
  }

  Future<void> clearRecent() async {
    final key = _key(_recentKey);
    _recentSetIds.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  Map<String, CardFamiliarity> ratingsFor(String wordSetId) =>
      Map.unmodifiable(_bySet[wordSetId] ?? const {});

  CardFamiliarity? ratingOf(String wordSetId, String en) =>
      _bySet[wordSetId]?[en];

  void rate(String wordSetId, String en, CardFamiliarity value) {
    final map = _bySet.putIfAbsent(wordSetId, () => {});
    map[en] = value;
    _schedulePersistProgress();
  }

  int ratedCount(String wordSetId) => _bySet[wordSetId]?.length ?? 0;

  int countOf(String wordSetId, CardFamiliarity value) {
    final map = _bySet[wordSetId];
    if (map == null) return 0;
    return map.values.where((v) => v == value).length;
  }

  void saveSpeakScore(
    String wordSetId,
    String en,
    int score, {
    int? pronunciation,
    int? fluency,
    int? integrity,
  }) {
    final safe = score.clamp(0, 100);
    int? clampDim(int? value) => value?.clamp(0, 100);
    final pron = clampDim(pronunciation);
    final flu = clampDim(fluency);
    final integ = clampDim(integrity);
    _speakScores['$wordSetId::$en'] = safe;
    _speakEvents.add(
      StudySpeakEvent(
        wordSetId: wordSetId,
        word: en,
        score: safe,
        pronunciation: pron,
        fluency: flu,
        integrity: integ,
        createdAt: DateTime.now(),
      ),
    );
    if (_speakEvents.length > _maxSpeakEvents) {
      _speakEvents.removeRange(0, _speakEvents.length - _maxSpeakEvents);
    }
    _schedulePersistProgress();
    final parsedSetId = int.tryParse(wordSetId);
    final wrong = _wrongCounts['$wordSetId::$en'] ?? 0;
    // fire-and-forget
    StudyApiService().uploadSpeakScore(
      word: en,
      score: safe,
      wordSetId: parsedSetId,
      wrongCount: wrong,
      pronunciation: pron,
      fluency: flu,
      integrity: integ,
    );
  }

  int? speakScore(String wordSetId, String en) =>
      _speakScores['$wordSetId::$en'];

  void markWrong(String wordSetId, String en) {
    final key = '$wordSetId::$en';
    _wrongCounts[key] = (_wrongCounts[key] ?? 0) + 1;
    _schedulePersistProgress();
  }

  /// 完成一轮学习时上报一条学习记录（失败忽略）。
  void recordStudyEvent({
    required String title,
    String subtitle = '',
    String result = '',
    String kind = '',
  }) {
    StudyApiService().recordEvent(
      title: title,
      subtitle: subtitle,
      result: result,
      kind: kind,
    );
  }

  int wrongCount(String wordSetId, String en) =>
      _wrongCounts['$wordSetId::$en'] ?? 0;

  void markOpened(String wordSetId) {
    final id = wordSetId.trim();
    if (id.isEmpty) return;
    _recentSetIds.remove(id);
    _recentSetIds.insert(0, id);
    if (_recentSetIds.length > 12) {
      _recentSetIds.removeRange(12, _recentSetIds.length);
    }
    unawaited(_persistRecent());
  }

  bool wasOpenedRecently(String wordSetId) => _recentSetIds.contains(wordSetId);

  int recentIndex(String wordSetId) => _recentSetIds.indexOf(wordSetId);

  Map<String, int> allSpeakScores() => Map.unmodifiable(_speakScores);

  Map<String, int> allWrongCounts() => Map.unmodifiable(_wrongCounts);

  List<StudySpeakEvent> speakEvents({int? recentDays}) {
    if (recentDays == null) return List.unmodifiable(_speakEvents);
    final cutoff = DateTime.now().subtract(Duration(days: recentDays));
    return _speakEvents.where((e) => e.createdAt.isAfter(cutoff)).toList();
  }

  double completionRatio(String wordSetId, int totalWords) {
    if (totalWords <= 0) return 0;
    final known = countOf(wordSetId, CardFamiliarity.known) +
        countOf(wordSetId, CardFamiliarity.mastered);
    return (known / totalWords).clamp(0, 1);
  }

  static Map<String, Map<String, String>> _encodeRatings(
    Map<String, Map<String, CardFamiliarity>> source,
  ) {
    return {
      for (final entry in source.entries)
        entry.key: {
          for (final word in entry.value.entries) word.key: word.value.name,
        },
    };
  }

  static Map<String, Map<String, CardFamiliarity>> _decodeRatings(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, Map<String, CardFamiliarity>>{};
      for (final entry in decoded.entries) {
        final setId = entry.key.toString().trim();
        final value = entry.value;
        if (setId.isEmpty || value is! Map) continue;
        final words = <String, CardFamiliarity>{};
        for (final wordEntry in value.entries) {
          final en = wordEntry.key.toString().trim();
          final rating = _parseFamiliarity(wordEntry.value);
          if (en.isEmpty || rating == null) continue;
          words[en] = rating;
        }
        if (words.isNotEmpty) out[setId] = words;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static CardFamiliarity? _parseFamiliarity(dynamic raw) {
    final name = raw?.toString().trim() ?? '';
    for (final value in CardFamiliarity.values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static Map<String, int> _decodeIntMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, int>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value;
        final n = value is int ? value : int.tryParse(value?.toString() ?? '');
        if (key.isEmpty || n == null) continue;
        out[key] = n;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static List<StudySpeakEvent> _decodeSpeakEvents(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <StudySpeakEvent>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final event = StudySpeakEvent.fromJson(item);
          if (event != null) out.add(event);
        } else if (item is Map) {
          final event = StudySpeakEvent.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (event != null) out.add(event);
        }
      }
      if (out.length > _maxSpeakEvents) {
        return out.sublist(out.length - _maxSpeakEvents);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
