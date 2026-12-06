import '../data/demo_word_sets.dart';
import '../models/user_session.dart';
import 'auth_service.dart';
import 'books_api_service.dart';
import 'homework_api_service.dart';
import 'word_set_api_service.dart';

class StudyCatalogService {
  StudyCatalogService._();
  static final StudyCatalogService instance = StudyCatalogService._();

  final AuthService _auth = AuthService();
  final _homeworkApi = HomeworkApiService();
  final _books = BooksApiService();
  final _wordSets = WordSetApiService();

  var _loaded = false;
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

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loaded && !force) return;
    if (_inflight != null) return _inflight!;
    _inflight = _load(force: force);
    try {
      await _inflight;
    } finally {
      _inflight = null;
    }
  }

  Future<void> _load({required bool force}) async {
    _error = null;
    try {
      final session = await _auth.restoreSession();
      final role = session?.role;
      if (role == UserRole.student) {
        final hw = await _homeworkApi.listStudent();
        _homeworkSets = [for (final h in hw) h.wordSet];
      } else {
        _homeworkSets = const [];
      }
      _textbooks = await _books.listTextbookWordSets();
      if (role == UserRole.teacher) {
        // 测试数据由服务端 seed（测试老师 2001「日常口语小词本」），不在客户端造假。
        _mine = await _wordSets.listMine();
      } else {
        // 学生暂无自建词集接口，作业/课本走其它区块。
        _mine = const [];
      }
      _loaded = true;
      _error = null;
    } catch (e) {
      _loaded = false;
      _homeworkSets = const [];
      _textbooks = const [];
      _mine = const [];
      _error = e.toString();
      rethrow;
    }
  }
}
