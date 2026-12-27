import 'package:flutter/foundation.dart';

import '../data/demo_word_sets.dart';
import '../models/user_session.dart';
import 'account_scope.dart';
import 'auth_service.dart';
import 'books_api_service.dart';
import 'homework_api_service.dart';
import 'study_catalog_cache.dart';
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
  /// 只在退出 / 换号时 +1；读盘和写盘据此判断账号是否还是同一个。
  var _epoch = 0;
  Future<void>? _inflight;
  Future<void>? _hydrating;
  var _fromCache = false;
  /// 本机缓存里现在的内容；网络结果没变就不重写 2MB 文件。
  StudyCatalogSnapshot? _saved;
  String? _error;
  List<DemoWordSet> _homeworkSets = const [];
  List<DemoWordSet> _textbooks = const [];
  List<DemoWordSet> _mine = const [];

  bool get isLoaded => _loaded;
  bool get isLoading => _inflight != null;
  /// 当前展示的是本机缓存，后台刷新还没成功。
  bool get isShowingCache => _fromCache;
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
    _epoch++;
    _loaded = false;
    _loadedForUsername = null;
    _inflight = null;
    _hydrating = null;
    _fromCache = false;
    _saved = null;
    _error = null;
    _homeworkSets = const [];
    _textbooks = const [];
    _mine = const [];
    notifyListeners();
  }

  /// 「清理缓存」用：删掉本账号的目录文件，页面上的数据照常显示，下次刷新再写回。
  Future<void> clearDiskCache() async {
    _saved = null;
    final owner = AccountScope.owner;
    if (owner != null) await StudyCatalogCache.clear(owner);
  }

  /// 本机有缓存时先用缓存返回、后台刷新；[force] 时等网络结果。
  Future<void> ensureLoaded({bool force = false}) async {
    final session = await _auth.restoreSession();
    final username = session?.username;
    final staleAccount =
        _loaded && username != null && username != _loadedForUsername;
    if (_loaded && !force && !staleAccount) return;
    if ((!_loaded || staleAccount) && session != null) {
      await _hydrate(session.username, session.role);
      final ready = _loaded && _loadedForUsername == username;
      if (ready && !force) {
        _refresh(username).ignore();
        return;
      }
    }
    if (_inflight != null && !force && !staleAccount) return _inflight!;
    return _refresh(username, restart: true);
  }

  Future<void> _refresh(String? username, {bool restart = false}) async {
    final pending = _inflight;
    if (pending != null && !restart) return pending;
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

  Future<void> _hydrate(String username, UserRole role) {
    return _hydrating ??= _readCache(username, role).whenComplete(() {
      _hydrating = null;
    });
  }

  Future<void> _readCache(String username, UserRole role) async {
    final epoch = _epoch;
    final snapshot = await StudyCatalogCache.read(username);
    if (snapshot == null || snapshot.role != role) return;
    if (epoch != _epoch) return;
    // 读盘期间网络结果已经到了，不拿旧缓存盖掉。
    if (_loaded && _loadedForUsername == username) return;
    final _Parsed parsed;
    try {
      parsed = _parse(snapshot);
    } catch (_) {
      return;
    }
    _apply(parsed);
    _loaded = true;
    _loadedForUsername = username;
    _fromCache = true;
    _saved = snapshot;
    _error = null;
    notifyListeners();
  }

  Future<void> _load({
    required String? sessionUsername,
    required int generation,
  }) async {
    _error = null;
    final epoch = _epoch;
    try {
      final session = await _auth.restoreSession();
      if (generation != _generation) return;
      final role = session?.role;
      final username = session?.username ?? sessionUsername;
      // 三个接口互不依赖，并行拉；首屏等最慢的那个，而不是三个相加。
      final bodies = await Future.wait<String?>([
        role == UserRole.student
            ? _homeworkApi.fetchStudentListBody()
            : Future<String?>.value(),
        _books.fetchTextbooksBody(),
        // 测试数据由服务端 seed（测试老师 2001「日常口语小词本」），不在客户端造假。
        role == UserRole.teacher
            ? _wordSets.fetchMineBody()
            : Future<String?>.value(),
      ]);
      if (generation != _generation) return;
      final snapshot = StudyCatalogSnapshot(
        role: role ?? UserRole.student,
        homework: bodies[0],
        books: bodies[1]!,
        mine: bodies[2],
      );
      _apply(_parse(snapshot));
      _loaded = true;
      _loadedForUsername = username;
      _fromCache = false;
      _error = null;
      if (username != null && role != null) {
        _persist(username, snapshot, epoch);
      }
    } catch (e) {
      if (generation != _generation) return;
      _error = e.toString();
      // 已经在展示本账号的数据（缓存或上一次结果）就留着，只报错。
      final keep = _loaded && _loadedForUsername == sessionUsername;
      if (!keep) {
        _loaded = false;
        _loadedForUsername = null;
        _fromCache = false;
        _homeworkSets = const [];
        _textbooks = const [];
        _mine = const [];
      }
      rethrow;
    } finally {
      if (generation == _generation) {
        notifyListeners();
      }
    }
  }

  void _persist(String username, StudyCatalogSnapshot snapshot, int epoch) {
    final saved = _saved;
    if (saved != null && saved.sameAs(snapshot)) return;
    StudyCatalogCache.write(
      username,
      snapshot,
      stillCurrent: () => epoch == _epoch,
    ).then((_) {
      if (epoch == _epoch) _saved = snapshot;
    }).ignore();
  }

  _Parsed _parse(StudyCatalogSnapshot s) {
    final homework = s.homework;
    final mine = s.mine;
    return _Parsed(
      homework: homework == null
          ? const []
          : [
              for (final h in HomeworkApiService.parseStudentList(homework))
                h.wordSet,
            ],
      textbooks: BooksApiService.parseTextbookWordSets(s.books),
      // 学生暂无自建词集接口，作业/课本走其它区块。
      mine: mine == null ? const [] : WordSetApiService.parseMine(mine),
    );
  }

  void _apply(_Parsed parsed) {
    _homeworkSets = parsed.homework;
    _textbooks = parsed.textbooks;
    _mine = parsed.mine;
  }
}

class _Parsed {
  const _Parsed({
    required this.homework,
    required this.textbooks,
    required this.mine,
  });

  final List<DemoWordSet> homework;
  final List<DemoWordSet> textbooks;
  final List<DemoWordSet> mine;
}
