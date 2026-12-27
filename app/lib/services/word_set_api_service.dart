import 'dart:convert';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import '../data/word_entry_adapter.dart';
import 'api_http.dart';
import 'auth_service.dart';

class WordSetApiService {
  WordSetApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<List<DemoWordSet>> listMine() async {
    return parseMine(await fetchMineBody());
  }

  /// 老师 `/teacher/word-sets` 原文；学习目录缓存直接存它，读回来走同一个解析。
  Future<String> fetchMineBody() async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiGet(token, ApiConfig.uri('/teacher/word-sets'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    return response.body;
  }

  static List<DemoWordSet> parseMine(String body) {
    final raw = jsonDecode(body);
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) teacherWordSetToDemo(item),
    ];
  }

  Future<DemoWordSet> fetchOne(int setId) async {
    final sets = await listMine();
    for (final s in sets) {
      if (parseTeacherWordSetId(s.id) == setId) return s;
    }
    throw ApiHttpException('词集不存在');
  }

  Future<DemoWordSet> create({
    required String title,
    String subtitle = '',
    List<DemoWord> entries = const [],
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiPost(
      token,
      ApiConfig.uri('/teacher/word-sets'),
      body: {
        'title': title.trim(),
        'subtitle': subtitle.trim(),
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final setId = (data['id'] as num?)?.toInt();
    if (setId == null) {
      throw ApiHttpException('创建词集失败');
    }
    if (entries.isNotEmpty) {
      await replaceEntries(setId, entries);
      return fetchOne(setId);
    }
    return teacherWordSetToDemo(data);
  }

  Future<DemoWordSet> updateMeta({
    required int setId,
    String? title,
    String? subtitle,
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title.trim();
    if (subtitle != null) body['subtitle'] = subtitle.trim();
    final response = await apiPatch(
      token,
      ApiConfig.uri('/teacher/word-sets/$setId'),
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return teacherWordSetToDemo(data);
  }

  Future<void> deleteSet(int setId) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiDelete(
      token,
      ApiConfig.uri('/teacher/word-sets/$setId'),
    );
    if (response.statusCode != 204 &&
        (response.statusCode < 200 || response.statusCode >= 300)) {
      throw ApiHttpException(parseApiDetail(response));
    }
  }

  Future<void> replaceEntries(int setId, List<DemoWord> entries) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiPut(
      token,
      ApiConfig.uri('/teacher/word-sets/$setId/entries'),
      body: {
        'entries': [for (final w in entries) demoWordToEntryJson(w)],
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
  }
}