import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/account_scope.dart';
import 'demo_words.dart';
import 'homework_modes.dart';

enum WordSetSource { homework, textbook, mine, demo }

class DemoWordSet {
  const DemoWordSet({
    required this.id,
    required this.title,
    required this.source,
    required this.words,
    this.subtitle,
    this.bookId,
    this.bookTitle,
    this.unitTitle,
    this.allowedModes,
    this.homeworkDone,
    this.homeworkMasteryReady,
    this.homeworkMasteredCount,
    this.homeworkMasteryWordCount,
    this.homeworkWordMastery = const [],
    this.speakPassScore = kDefaultSpeakPassScore,
  });

  final String id;
  final String title;
  final WordSetSource source;
  final List<DemoWord> words;
  final String? subtitle;

  /// 教材单元所属书本（仅 WordSetSource.textbook）。
  final int? bookId;
  final String? bookTitle;
  final String? unitTitle;

  /// 仅作业：老师开放的练习模式；null = 全开放。
  final Set<HomeworkMode>? allowedModes;

  /// 仅作业：是否已交作业（老师可见完成态）。
  final bool? homeworkDone;

  /// 仅作业：系统判定是否已全部过关，可以交。
  final bool? homeworkMasteryReady;
  final int? homeworkMasteredCount;
  final int? homeworkMasteryWordCount;
  final List<HomeworkWordMastery> homeworkWordMastery;

  /// 后台配置的作业跟读过关分。
  final int speakPassScore;

  bool allowsMode(HomeworkMode mode) {
    if (source != WordSetSource.homework) return true;
    final allowed = allowedModes;
    if (allowed == null || allowed.isEmpty) return true;
    return allowed.contains(mode);
  }

  int get wordCount => words.length;

  String get sourceLabel => switch (source) {
        WordSetSource.homework => '作业',
        WordSetSource.textbook => '课本',
        WordSetSource.mine => '我的',
        WordSetSource.demo => '练习',
      };

  /// 单元列表里用短标题；其它场景仍用完整 title。
  String get shortTitle =>
      (unitTitle != null && unitTitle!.trim().isNotEmpty) ? unitTitle! : title;

  DemoWordSet copyWith({
    String? id,
    String? title,
    WordSetSource? source,
    List<DemoWord>? words,
    String? subtitle,
    int? bookId,
    String? bookTitle,
    String? unitTitle,
    Set<HomeworkMode>? allowedModes,
    bool? homeworkDone,
    bool? homeworkMasteryReady,
    int? homeworkMasteredCount,
    int? homeworkMasteryWordCount,
    List<HomeworkWordMastery>? homeworkWordMastery,
  }) {
    return DemoWordSet(
      id: id ?? this.id,
      title: title ?? this.title,
      source: source ?? this.source,
      words: words ?? this.words,
      subtitle: subtitle ?? this.subtitle,
      bookId: bookId ?? this.bookId,
      bookTitle: bookTitle ?? this.bookTitle,
      unitTitle: unitTitle ?? this.unitTitle,
      allowedModes: allowedModes ?? this.allowedModes,
      homeworkDone: homeworkDone ?? this.homeworkDone,
      homeworkMasteryReady: homeworkMasteryReady ?? this.homeworkMasteryReady,
      homeworkMasteredCount:
          homeworkMasteredCount ?? this.homeworkMasteredCount,
      homeworkMasteryWordCount:
          homeworkMasteryWordCount ?? this.homeworkMasteryWordCount,
      homeworkWordMastery: homeworkWordMastery ?? this.homeworkWordMastery,
      speakPassScore: speakPassScore,
    );
  }
}

/// 服务端没给过关分时的默认值。
const int kDefaultSpeakPassScore = 60;

int parseSpeakPassScore(Object? raw) =>
    raw is num && raw >= 1 && raw <= 100 ? raw.round() : kDefaultSpeakPassScore;

class HomeworkWordMastery {
  const HomeworkWordMastery({
    required this.word,
    this.cardsDone = false,
    this.choicePassed = false,
    this.spellPassed = false,
    this.speakScore,
    this.speakWaived = false,
    this.mastered = false,
  });

  final String word;
  final bool cardsDone;
  final bool choicePassed;
  final bool spellPassed;
  final double? speakScore;
  final bool speakWaived;
  final bool mastered;

  bool speakPassed(int passScore) =>
      speakWaived || (speakScore != null && speakScore! >= passScore);
}

/// 教材书本（由单元词集按 bookId 聚合）。
class TextbookBook {
  const TextbookBook({
    required this.bookId,
    required this.title,
    required this.units,
  });

  final int bookId;
  final String title;
  final List<DemoWordSet> units;

  int get unitCount => units.length;
  int get wordCount => units.fold<int>(0, (sum, u) => sum + u.wordCount);
}

/// 保持接口返回的书本顺序，按 bookId 聚合单元。
List<TextbookBook> groupTextbookBooks(List<DemoWordSet> sets) {
  final order = <int>[];
  final buckets = <int, List<DemoWordSet>>{};
  final titles = <int, String>{};
  for (final set in sets) {
    if (set.source != WordSetSource.textbook) continue;
    final id = set.bookId;
    if (id == null) continue;
    if (!buckets.containsKey(id)) {
      order.add(id);
      buckets[id] = <DemoWordSet>[];
      titles[id] = (set.bookTitle != null && set.bookTitle!.trim().isNotEmpty)
          ? set.bookTitle!
          : '教材';
    }
    buckets[id]!.add(set);
  }
  return [
    for (final id in order)
      TextbookBook(
        bookId: id,
        title: titles[id]!,
        units: List<DemoWordSet>.unmodifiable(buckets[id]!),
      ),
  ];
}

/// 本地不再内置 mock 词集；学习/游戏一律走线上目录。
final demoWordSets = <DemoWordSet>[];

/// 本地记住上次选中的词集（兼作进程内缓存）
String? lastPlayedWordSetId;

/// 各玩法各自记住上次词集，避免对对碰 / 星词突击互相覆盖。
final Map<String, String> lastPlayedWordSetIdByGame = {};

const _prefsKeyLastWordSet = 'last_played_word_set_id';
const _prefsKeyByGamePrefix = 'last_played_word_set_by_game_';

var _wordSetMemoryHydrated = false;
String? _wordSetMemoryOwner;

String? lastWordSetIdForGame(String gameKey) =>
    lastPlayedWordSetIdByGame[gameKey];

/// 退出或换号时清掉上一个账号记住的词集。
void resetWordSetMemory() {
  lastPlayedWordSetId = null;
  lastPlayedWordSetIdByGame.clear();
  _wordSetMemoryHydrated = false;
  _wordSetMemoryOwner = null;
}

/// 从本地磁盘灌入当前账号上次选中的词集（同一账号只真正读盘一次）。
Future<void> ensureWordSetMemoryLoaded() async {
  final owner = AccountScope.owner;
  if (_wordSetMemoryHydrated && _wordSetMemoryOwner == owner) return;
  resetWordSetMemory();
  _wordSetMemoryHydrated = true;
  _wordSetMemoryOwner = owner;
  try {
    final prefs = await SharedPreferences.getInstance();
    await AccountScope.dropLegacy(
      prefs,
      const [_prefsKeyLastWordSet],
      keyPrefix: _prefsKeyByGamePrefix,
    );
    final global = prefs.getString(
      AccountScope.keyFor(_prefsKeyLastWordSet, owner),
    );
    if (global != null && global.isNotEmpty) {
      lastPlayedWordSetId = global;
    }
    final byGamePrefix = AccountScope.keyFor(_prefsKeyByGamePrefix, owner);
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(byGamePrefix)) continue;
      final gameKey = key.substring(byGamePrefix.length);
      final id = prefs.getString(key);
      if (gameKey.isEmpty || id == null || id.isEmpty) continue;
      lastPlayedWordSetIdByGame[gameKey] = id;
    }
  } catch (_) {
    // 读失败就用内存默认，不影响进房
  }
}

/// 学习页刚点开的词集，只记在内存里。
/// 要先读完盘再写，否则之后的首次读盘会把它清掉。
Future<void> noteStudiedWordSet(String wordSetId) async {
  await ensureWordSetMemoryLoaded();
  lastPlayedWordSetId = wordSetId;
}

Future<void> rememberWordSetForGame(String gameKey, String wordSetId) async {
  lastPlayedWordSetIdByGame[gameKey] = wordSetId;
  lastPlayedWordSetId = wordSetId;
  final byGameKey = AccountScope.key('$_prefsKeyByGamePrefix$gameKey');
  final lastKey = AccountScope.key(_prefsKeyLastWordSet);
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(byGameKey, wordSetId);
    await prefs.setString(lastKey, wordSetId);
  } catch (_) {}
}

DemoWordSet? findDemoWordSet(String id) {
  for (final s in demoWordSets) {
    if (s.id == id) return s;
  }
  return null;
}

List<DemoWordSet> wordSetsBySource(WordSetSource source) =>
    demoWordSets.where((s) => s.source == source).toList();

/// 兼容旧调用：无本地 mock 时返回 null，由调用方改走线上目录。
DemoWordSet? defaultWordSetOrNull() {
  final last = lastPlayedWordSetId;
  if (last != null) {
    final found = findDemoWordSet(last);
    if (found != null) return found;
  }
  if (demoWordSets.isEmpty) return null;
  return demoWordSets.first;
}

@Deprecated('Use StudyCatalogService / defaultWordSetOrNull')
DemoWordSet defaultWordSet() {
  final found = defaultWordSetOrNull();
  if (found != null) return found;
  return const DemoWordSet(
    id: 'empty',
    title: '暂无词集',
    source: WordSetSource.demo,
    words: [],
    subtitle: '请先从线上加载词库',
  );
}

List<DemoWord> pickWords(
  List<DemoWord> source, {
  required int count,
  Random? random,
}) {
  final rnd = random ?? Random();
  final pool = List<DemoWord>.from(source)..shuffle(rnd);
  if (pool.length <= count) return pool;
  return pool.take(count).toList();
}
