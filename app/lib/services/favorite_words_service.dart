import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import 'api_http.dart';
import 'auth_service.dart';

const kFavoritePracticeLimit = 30;

enum FavoriteSourceType { textbook, homework, mine, other }

FavoriteSourceType favoriteSourceFromWordSet(WordSetSource source) {
  return switch (source) {
    WordSetSource.textbook => FavoriteSourceType.textbook,
    WordSetSource.homework => FavoriteSourceType.homework,
    WordSetSource.mine => FavoriteSourceType.mine,
    WordSetSource.demo => FavoriteSourceType.other,
  };
}

String favoriteSourceTitleForSet(DemoWordSet set) {
  switch (set.source) {
    case WordSetSource.textbook:
      final book = (set.bookTitle ?? '').trim();
      final unit = (set.unitTitle ?? set.shortTitle).trim();
      if (book.isNotEmpty && unit.isNotEmpty) return '$book · $unit';
      if (unit.isNotEmpty) return unit;
      return set.title;
    case WordSetSource.homework:
    case WordSetSource.mine:
    case WordSetSource.demo:
      return set.title.trim().isEmpty ? '其它' : set.title.trim();
  }
}

class FavoriteWord {
  const FavoriteWord({
    required this.id,
    required this.wordKey,
    required this.en,
    required this.zh,
    required this.ipa,
    required this.sourceType,
    required this.sourceTitle,
    required this.createdAt,
  });

  final int id;
  final String wordKey;
  final String en;
  final String zh;
  final String ipa;
  final FavoriteSourceType sourceType;
  final String sourceTitle;
  final DateTime createdAt;

  DemoWord toDemoWord() {
    return DemoWord(
      en: en,
      zh: zh,
      ipaUk: ipa.isEmpty ? null : ipa,
      ipaUs: ipa.isEmpty ? null : ipa,
    );
  }

  factory FavoriteWord.fromJson(Map<String, dynamic> json) {
    final sourceRaw = (json['source_type'] as String?)?.trim().toLowerCase() ?? 'other';
    final sourceType = switch (sourceRaw) {
      'textbook' => FavoriteSourceType.textbook,
      'homework' => FavoriteSourceType.homework,
      'mine' => FavoriteSourceType.mine,
      _ => FavoriteSourceType.other,
    };
    final createdRaw = json['created_at'] as String?;
    return FavoriteWord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      wordKey: (json['word_key'] as String?)?.trim() ?? '',
      en: (json['en'] as String?)?.trim() ?? '',
      zh: (json['zh'] as String?)?.trim() ?? '',
      ipa: (json['ipa'] as String?)?.trim() ?? '',
      sourceType: sourceType,
      sourceTitle: (json['source_title'] as String?)?.trim().isNotEmpty == true
          ? (json['source_title'] as String).trim()
          : '其它',
      createdAt: createdRaw != null
          ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class FavoriteWordsPage {
  const FavoriteWordsPage({
    required this.items,
    required this.hasMore,
    required this.offset,
    required this.limit,
    required this.total,
  });

  final List<FavoriteWord> items;
  final bool hasMore;
  final int offset;
  final int limit;
  final int total;
}

class FavoriteWordGroup {
  const FavoriteWordGroup({
    required this.sourceType,
    required this.sourceTitle,
    required this.words,
  });

  final FavoriteSourceType sourceType;
  final String sourceTitle;
  final List<FavoriteWord> words;

  int get wordCount => words.length;

  DemoWordSet toPracticeSet({int limit = kFavoritePracticeLimit}) {
    final slice = words.take(limit).map((w) => w.toDemoWord()).toList();
    return DemoWordSet(
      id: 'fav_${sourceType.name}_${sourceTitle.hashCode}',
      title: sourceTitle,
      subtitle: words.length > limit
          ? '本组 ${words.length} 词 · 本轮练习前 $limit 个'
          : '收藏 · ${words.length} 词',
      source: WordSetSource.demo,
      words: slice,
    );
  }
}

class FavoriteWordsService extends ChangeNotifier {
  FavoriteWordsService._();
  static final FavoriteWordsService instance = FavoriteWordsService._();

  final AuthService _auth = AuthService();
  final Map<String, FavoriteWord> _byKey = {};
  int _total = 0;
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  /// 退出 / 换号时 +1；登录后在后台加载的收藏若回来时代数变了，说明已不是这个账号，丢弃。
  int _generation = 0;

  bool get isLoading => _loading;
  bool get isLoaded => _loaded;
  String? get loadError => _error;
  int get totalCount => _total;
  int get cachedCount => _byKey.length;
  List<FavoriteWord> get items {
    final list = _byKey.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  static String normalizeKey(String en) {
    return en.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  bool isFavorite(String en) {
    final key = normalizeKey(en);
    if (key.isEmpty) return false;
    return _byKey.containsKey(key);
  }

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loading) return;
    if (_loaded && !force) return;
    await refresh();
  }

  Future<void> refresh() async {
    final generation = _generation;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final page = await fetchPage(limit: 100, offset: 0);
      final byKey = <String, FavoriteWord>{
        for (final e in page.items) e.wordKey: e,
      };
      var total = page.total;
      var offset = page.items.length;
      var hasMore = page.hasMore;
      // 预拉全量 key 便于星标状态；分组页另走分页搜索。
      while (hasMore && offset < 500) {
        final next = await fetchPage(limit: 100, offset: offset);
        for (final item in next.items) {
          byKey[item.wordKey] = item;
        }
        total = next.total;
        offset += next.items.length;
        hasMore = next.hasMore;
        if (next.items.isEmpty) break;
      }
      if (generation != _generation) return;
      _byKey
        ..clear()
        ..addAll(byKey);
      _total = total;
      _loaded = true;
    } on ApiHttpException catch (e) {
      if (generation == _generation) _error = e.message;
    } catch (_) {
      if (generation == _generation) _error = '收藏加载失败';
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void resetLocalState() {
    _generation++;
    _byKey.clear();
    _total = 0;
    _loaded = false;
    _loading = false;
    _error = null;
    notifyListeners();
  }

  Future<String> _requireToken() async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    return token;
  }

  Future<FavoriteWordsPage> fetchPage({
    int limit = 50,
    int offset = 0,
    String? q,
  }) async {
    final token = await _requireToken();
    final params = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
    };
    final keyword = q?.trim();
    if (keyword != null && keyword.isNotEmpty) {
      params['q'] = keyword;
    }
    final uri = ApiConfig.uri('/study/favorites').replace(queryParameters: params);
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) {
      throw ApiHttpException('收藏数据异常');
    }
    final rawItems = data['items'];
    final items = <FavoriteWord>[];
    if (rawItems is List) {
      for (final row in rawItems) {
        if (row is Map<String, dynamic>) {
          items.add(FavoriteWord.fromJson(row));
        } else if (row is Map) {
          items.add(FavoriteWord.fromJson(Map<String, dynamic>.from(row)));
        }
      }
    }
    return FavoriteWordsPage(
      items: items,
      hasMore: data['has_more'] == true,
      offset: (data['offset'] as num?)?.toInt() ?? offset,
      limit: (data['limit'] as num?)?.toInt() ?? limit,
      total: (data['total'] as num?)?.toInt() ?? items.length,
    );
  }

  Future<String?> toggle({
    required DemoWord word,
    required DemoWordSet wordSet,
  }) async {
    final key = normalizeKey(word.en);
    if (key.isEmpty) return '单词无效';
    if (isFavorite(word.en)) {
      return remove(word.en);
    }
    return add(
      word: word,
      sourceType: favoriteSourceFromWordSet(wordSet.source),
      sourceTitle: favoriteSourceTitleForSet(wordSet),
    );
  }

  Future<String?> add({
    required DemoWord word,
    required FavoriteSourceType sourceType,
    required String sourceTitle,
  }) async {
    late final String token;
    try {
      token = await _requireToken();
    } on ApiHttpException catch (e) {
      return e.message;
    }
    final key = normalizeKey(word.en);
    if (key.isEmpty) return '单词无效';

    final optimistic = FavoriteWord(
      id: -1,
      wordKey: key,
      en: word.en.trim(),
      zh: word.zh.trim(),
      ipa: (word.ipaUk ?? word.ipaUs ?? '').trim(),
      sourceType: sourceType,
      sourceTitle: sourceTitle.trim().isEmpty ? '其它' : sourceTitle.trim(),
      createdAt: DateTime.now(),
    );
    _byKey[key] = optimistic;
    if (_total < _byKey.length) _total = _byKey.length;
    notifyListeners();

    try {
      final response = await apiPut(
        token,
        ApiConfig.uri('/study/favorites'),
        body: {
          'en': optimistic.en,
          'zh': optimistic.zh,
          'ipa': optimistic.ipa,
          'source_type': sourceType.name,
          'source_title': optimistic.sourceTitle,
        },
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _byKey.remove(key);
        notifyListeners();
        return parseApiDetail(response);
      }
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        final saved = FavoriteWord.fromJson(data);
        _byKey[saved.wordKey] = saved;
      }
      notifyListeners();
      return null;
    } on ApiHttpException catch (e) {
      _byKey.remove(key);
      notifyListeners();
      return e.message;
    } catch (_) {
      _byKey.remove(key);
      notifyListeners();
      return '收藏失败，请稍后重试';
    }
  }

  Future<String?> remove(String en) async {
    late final String token;
    try {
      token = await _requireToken();
    } on ApiHttpException catch (e) {
      return e.message;
    }
    final key = normalizeKey(en);
    if (key.isEmpty) return '单词无效';
    final prev = _byKey.remove(key);
    if (_total > 0) _total -= 1;
    notifyListeners();
    try {
      final uri = ApiConfig.uri('/study/favorites/${Uri.encodeComponent(key)}');
      final response = await apiDelete(token, uri);
      if (response.statusCode == 204 ||
          (response.statusCode >= 200 && response.statusCode < 300)) {
        return null;
      }
      if (prev != null) {
        _byKey[key] = prev;
        _total += 1;
        notifyListeners();
      }
      return parseApiDetail(response);
    } on ApiHttpException catch (e) {
      if (prev != null) {
        _byKey[key] = prev;
        _total += 1;
        notifyListeners();
      }
      return e.message;
    } catch (_) {
      if (prev != null) {
        _byKey[key] = prev;
        _total += 1;
        notifyListeners();
      }
      return '取消收藏失败';
    }
  }

  /// 用当前缓存（或传入列表）按来源分组；组顺序：最近收藏所在组优先。
  List<FavoriteWordGroup> groupItems(Iterable<FavoriteWord> words) {
    final order = <String>[];
    final buckets = <String, List<FavoriteWord>>{};
    final types = <String, FavoriteSourceType>{};
    for (final word in words) {
      final title = word.sourceTitle.trim().isEmpty ? '其它' : word.sourceTitle.trim();
      final key = '${word.sourceType.name}::$title';
      if (!buckets.containsKey(key)) {
        order.add(key);
        buckets[key] = <FavoriteWord>[];
        types[key] = word.sourceType;
      }
      buckets[key]!.add(word);
    }
    return [
      for (final key in order)
        FavoriteWordGroup(
          sourceType: types[key]!,
          sourceTitle: key.split('::').last,
          words: List<FavoriteWord>.unmodifiable(buckets[key]!),
        ),
    ];
  }

  DemoWordSet buildEntryWordSet() {
    return DemoWordSet(
      id: 'favorites',
      title: '收藏词本',
      subtitle: _total <= 0
          ? '点学词卡片上的星标收藏，换手机也能同步'
          : '已收藏 $_total 词 · 按来源分组练习',
      source: WordSetSource.demo,
      words: const [],
    );
  }
}
