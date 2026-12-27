import 'dart:convert';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart';
import '../data/word_entry_adapter.dart';
import 'api_http.dart';
import 'auth_service.dart';

class BooksApiService {
  BooksApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<List<DemoWordSet>> listTextbookWordSets() async {
    return parseTextbookWordSets(await fetchTextbooksBody());
  }

  /// `/books` 原文；学习目录缓存直接存它，读回来走同一个解析。
  Future<String> fetchTextbooksBody() async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiGet(token, ApiConfig.uri('/books'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    return response.body;
  }

  static List<DemoWordSet> parseTextbookWordSets(String body) {
    final raw = jsonDecode(body);
    if (raw is! List) return const [];
    final out = <DemoWordSet>[];
    for (final book in raw) {
      if (book is! Map<String, dynamic>) continue;
      final bookId = (book['id'] as num?)?.toInt();
      if (bookId == null) continue;
      final bookTitle = (book['title'] as String?)?.trim().isNotEmpty == true
          ? (book['title'] as String).trim()
          : '教材';
      final units = book['units'];
      if (units is! List) continue;
      for (final unit in units) {
        if (unit is! Map<String, dynamic>) continue;
        final set = textbookUnitToWordSet(
          bookId: bookId,
          bookTitle: bookTitle,
          unit: unit,
        );
        if (set.wordCount > 0) out.add(set);
      }
    }
    return out;
  }
}
