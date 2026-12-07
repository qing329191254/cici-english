import 'package:flutter/foundation.dart';

import '../data/demo_word_sets.dart';
import '../models/user_session.dart';
import 'auth_service.dart';
import 'books_api_service.dart';
import 'homework_api_service.dart';
import 'word_set_api_service.dart';

class StudyCatalogService extends ChangeNotifier {
  StudyCatalogService._();
  static final StudyCatalogService instance = StudyCatalogService._();

  final AuthService _auth = AuthService();
  final _homeworkApi = HomeworkApiService();
  final _books = BooksApiService();
  final _wordSets = WordSetApiService();

  var _loaded = false;
  /// 当前缓存归属的登录名；切号后必须失效，避免学习首页外层仍显示上一账号作业。
  String? _loadedForUsername;
  var _generation = 0;
  Future<void>? _inflight;
  String? _error;
  List<DemoWordSet> _homeworkSets = const [];
  List<DemoWordSet> _textbooks = const [];
  List<DemoWordSet> _mine = const [];

  bool get isLoaded => _loaded;
  bool get isLoading => _inflight != null;
  String? get loadError => _error;
  List<DemoWordSet> get homeworkSets => _homeworkSets;
  List<DemoWordSet> get textbookSets => _textbooks;
  List<DemoWordSet> get mineSets => _mine;

  /// 作业 + 课本 + 我的，合并后的可选词集。
  List<DemoWordSet> get allSets => [
        ..._homeworkSets,
        ..._textbooks,
        ..._mine,
      ];

  DemoWordSet? findById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final s in allSets) {
      if (s.id == id) return s;
    }
    return null;
  }

  void resetLocalState() {
    _generation++;
    _loaded = false;
    _loadedForUsername = null;
    _inflight = null;
    _error = null;
    _homeworkSets = const [];
    _textbooks = const [];
    _mine = const [];
    notifyListeners();
  }

  Future<void> ensureLoaded({bool force = false}) async {
    final session = await _auth.restoreSession();
    final username = session?.username;
    final staleAccount =
        _loaded && username != null && username != _loadedForUsername;
    if (_loaded && !force && !staleAccount) return;
    if (_inflight != null && !force && !staleAccount) return _inflight!;
    final gen = ++_generation;
    final future = _load(sessionUsername: username, generation: gen);
    _inflight = future;
    try {
      await future;
    } finally {
      if (identical(_inflight, future)) {
        _inflight = null;
      }
    }
  }

  Future<void> _load({
    required String? sessionUsername,
    required int generation,
  }) async {
    _error = null;
    try {
      final session = await _auth.restoreSession();
      if (generation != _generation) return;
      final role = session?.role;
      final username = session?.username ?? sessionUsername;
      late final List<DemoWordSet> homeworkSets;
      late final List<DemoWordSet> textbooks;
      late final List<DemoWordSet> mine;
      if (role == UserRole.student) {
        final hw = await _homeworkApi.listStudent();
        if (generation != _generation) return;
        homeworkSets = [for (final h in hw) h.wordSet];
      } else {
        homeworkSets = const [];
      }
      textbooks = await _books.listTextbookWordSets();
      if (generation != _generation) return;
      if (role == UserRole.teacher) {
        // 测试数据由服务端 seed（测试老师 2001「日常口语小词本」），不在客户端造假。
        mine = await _wordSets.listMine();
        if (generation != _generation) return;
      } else {
        // 学生暂无自建词集接口，作业/课本走其它区块。
        mine = const [];
      }
      _homeworkSets = homeworkSets;
      _textbooks = textbooks;
      _mine = mine;
      _loaded = true;
      _loadedForUsername = username;
      _error = null;
    } catch (e) {
      if (generation != _generation) return;
      _loaded = false;
      _loadedForUsername = null;
      _homeworkSets = const [];
      _textbooks = const [];
      _mine = const [];
      _error = e.toString();
      rethrow;
    } finally {
      if (generation == _generation) {
        notifyListeners();
      }
    }
  }
}
