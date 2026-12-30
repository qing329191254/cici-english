import 'package:flutter/foundation.dart';

import '../data/demo_teacher_homework.dart';
import '../data/demo_word_sets.dart';
import 'account_scope.dart';
import 'books_api_service.dart';
import 'homework_api_service.dart';
import 'word_set_api_service.dart';

/// 老师端作业：列表与布置走服务端 `/teacher/homework`（摘要分页 + 详情按需）。
class TeacherHomeworkService extends ChangeNotifier {
  TeacherHomeworkService._();

  static final TeacherHomeworkService instance = TeacherHomeworkService._();

  final HomeworkApiService _api = HomeworkApiService();
  final WordSetApiService _wordSets = WordSetApiService();
  final BooksApiService _books = BooksApiService();

  List<TeacherHomeworkBatch> _active = const [];
  List<TeacherHomeworkBatch> _doneRecent = const [];
  List<TeacherHomeworkBatch> _doneOlder = const [];
  TeacherHomeworkCounts _counts = const TeacherHomeworkCounts();
  var _activeHasMore = false;
  var _doneRecentHasMore = false;
  var _doneOlderHasMore = false;
  var _loading = false;
  var _loadingMoreActive = false;
  var _loadingMoreDone = false;
  String? _loadError;
  String _query = '';
  int? _studentId;
  int? _groupId;

  List<DemoWordSet> _assignableSets = const [];
  String? _assignableOwner;

  /// 退出 / 换号时 +1；迟到返回的词集若代数变了，说明已不是这个账号，丢弃。
  int _generation = 0;

  static const doneDefaultDays = 30;
  static const donePageSize = 20;
  /// 首页单 Tab 预览条数：3 条 + 底部「查看全部」一般不用滚。
  static const homePreviewCount = 3;

  bool get isLoading => _loading;
  bool get isLoadingMoreActive => _loadingMoreActive;
  bool get isLoadingMoreDone => _loadingMoreDone;
  String? get loadError => _loadError;
  TeacherHomeworkCounts get counts => _counts;
  String get query => _query;
  int? get studentIdFilter => _studentId;
  int? get groupIdFilter => _groupId;
  bool get hasFilters =>
      _query.trim().isNotEmpty || _studentId != null || _groupId != null;

  List<TeacherHomeworkBatch> get activeBatches => List.unmodifiable(_active);

  bool get activeHasMore => _activeHasMore;

  TeacherHomeworkDonePage get donePage {
    return TeacherHomeworkDonePage(
      items: [..._doneRecent, ..._doneOlder],
      recentTotal: _counts.doneRecent,
      olderTotal: _counts.doneOlder,
      recentShown: _doneRecent.length,
      olderShown: _doneOlder.length,
      recentDays: doneDefaultDays,
      hasMoreRecent: _doneRecentHasMore,
      hasMoreOlder: _doneOlderHasMore,
    );
  }

  TeacherHomeworkBatch? findById(String id) {
    for (final list in [_active, _doneRecent, _doneOlder]) {
      for (final b in list) {
        if (b.id == id) return b;
      }
    }
    return null;
  }

  void _upsertLocal(TeacherHomeworkBatch batch) {
    TeacherHomeworkBatch replaceIn(List<TeacherHomeworkBatch> list) {
      final i = list.indexWhere((b) => b.id == batch.id);
      if (i < 0) return batch;
      list[i] = batch;
      return batch;
    }

    final active = [..._active];
    final recent = [..._doneRecent];
    final older = [..._doneOlder];
    replaceIn(active);
    replaceIn(recent);
    replaceIn(older);
    _active = active;
    _doneRecent = recent;
    _doneOlder = older;
  }

  /// 我的词集 + 教材单元（服务端）
  List<DemoWordSet> assignableWordSets() {
    final owner = AccountScope.owner;
    return owner != null && owner == _assignableOwner
        ? _assignableSets
        : const [];
  }

  void resetLocalState() {
    _generation++;
    _active = const [];
    _doneRecent = const [];
    _doneOlder = const [];
    _counts = const TeacherHomeworkCounts();
    _activeHasMore = false;
    _doneRecentHasMore = false;
    _doneOlderHasMore = false;
    _loading = false;
    _loadingMoreActive = false;
    _loadingMoreDone = false;
    _loadError = null;
    _query = '';
    _studentId = null;
    _groupId = null;
    _assignableSets = const [];
    _assignableOwner = null;
    notifyListeners();
  }

  /// 拉取可布置的词集；失败返回 false，并保留本账号上次拉到的结果。
  Future<bool> loadAssignableWordSets() async {
    final owner = AccountScope.owner;
    final generation = _generation;
    try {
      final (mine, textbooks) =
          await (_wordSets.listMine(), _books.listTextbookWordSets()).wait;
      if (owner == null ||
          owner != AccountScope.owner ||
          generation != _generation) {
        return false;
      }
      _assignableSets = [...mine, ...textbooks];
      _assignableOwner = owner;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<TeacherHomeworkListPage> _list({
    required String status,
    bool older = false,
    required int offset,
  }) {
    return _api.listTeacher(
      status: status,
      older: older,
      limit: donePageSize,
      offset: offset,
      query: _query,
      studentId: _studentId,
      groupId: _groupId,
    );
  }

  /// 更新搜索 / 分组 / 学生筛选并重新拉取列表。
  /// 分组与学生互斥：设学生会清分组，设分组会清学生。
  Future<String?> applyFilters({
    String? query,
    int? studentId,
    bool clearStudent = false,
    int? groupId,
    bool clearGroup = false,
  }) {
    if (query != null) _query = query.trim();
    if (clearStudent) {
      _studentId = null;
    } else if (studentId != null) {
      _studentId = studentId;
      _groupId = null;
    }
    if (clearGroup) {
      _groupId = null;
    } else if (groupId != null) {
      _groupId = groupId;
      _studentId = null;
    }
    return loadFromApi();
  }

  Future<String?> clearFilters() {
    _query = '';
    _studentId = null;
    _groupId = null;
    return loadFromApi();
  }

  Future<String?> loadFromApi() async {
    final generation = _generation;
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _list(status: 'active', offset: 0),
        _list(status: 'done', older: false, offset: 0),
      ]);
      if (generation != _generation) return null;
      final activePage = results[0];
      final doneRecentPage = results[1];
      _counts = activePage.counts;
      _active = activePage.items;
      _doneRecent = doneRecentPage.items;
      _doneOlder = const [];
      _activeHasMore = activePage.hasMore;
      _doneRecentHasMore = doneRecentPage.hasMore;
      // 近30天还有下一页时先不拉更早；否则允许点「加载更早」
      // （有筛选时全局 older 计数不可靠，交给后续请求的 has_more）
      _doneOlderHasMore = !_doneRecentHasMore;
      _loadError = null;
      return null;
    } catch (e) {
      if (generation != _generation) return null;
      _active = const [];
      _doneRecent = const [];
      _doneOlder = const [];
      _counts = const TeacherHomeworkCounts();
      _activeHasMore = false;
      _doneRecentHasMore = false;
      _doneOlderHasMore = false;
      _loadError = e.toString();
      return _loadError;
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<String?> loadMoreActive() async {
    if (_loadingMoreActive || !_activeHasMore) return null;
    final generation = _generation;
    _loadingMoreActive = true;
    notifyListeners();
    try {
      final page = await _list(status: 'active', offset: _active.length);
      if (generation != _generation) return null;
      _counts = page.counts;
      final seen = {for (final b in _active) b.id};
      _active = [
        ..._active,
        ...page.items.where((b) => !seen.contains(b.id)),
      ];
      _activeHasMore = page.hasMore;
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      if (generation == _generation) {
        _loadingMoreActive = false;
        notifyListeners();
      }
    }
  }

  Future<String?> loadMoreDone() async {
    if (_loadingMoreDone) return null;
    final generation = _generation;
    if (_doneRecentHasMore) {
      _loadingMoreDone = true;
      notifyListeners();
      try {
        final page = await _list(
          status: 'done',
          older: false,
          offset: _doneRecent.length,
        );
        if (generation != _generation) return null;
        _counts = page.counts;
        final seen = {for (final b in _doneRecent) b.id};
        _doneRecent = [
          ..._doneRecent,
          ...page.items.where((b) => !seen.contains(b.id)),
        ];
        _doneRecentHasMore = page.hasMore;
        if (!_doneRecentHasMore) {
          _doneOlderHasMore = true;
        }
        return null;
      } catch (e) {
        return e.toString();
      } finally {
        if (generation == _generation) {
          _loadingMoreDone = false;
          notifyListeners();
        }
      }
    }
    if (!_doneOlderHasMore) {
      return null;
    }
    _loadingMoreDone = true;
    notifyListeners();
    try {
      final page = await _list(
        status: 'done',
        older: true,
        offset: _doneOlder.length,
      );
      if (generation != _generation) return null;
      _counts = page.counts;
      final seen = {for (final b in _doneOlder) b.id};
      _doneOlder = [
        ..._doneOlder,
        ...page.items.where((b) => !seen.contains(b.id)),
      ];
      _doneOlderHasMore = page.hasMore;
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      if (generation == _generation) {
        _loadingMoreDone = false;
        notifyListeners();
      }
    }
  }

  Future<TeacherHomeworkBatch> fetchDetail(String batchId) async {
    final hwId = int.tryParse(
      RegExp(r'^hw_(\d+)$').firstMatch(batchId)?.group(1) ?? '',
    );
    if (hwId == null) {
      throw Exception('无效的作业 ID');
    }
    final generation = _generation;
    final detail = await _api.getTeacher(hwId);
    if (generation != _generation) return detail;
    _upsertLocal(detail);
    notifyListeners();
    return detail;
  }

  Future<TeacherHomeworkBatch> waiveStudentSpeak({
    required String batchId,
    required String studentId,
  }) async {
    final hwId = int.tryParse(
      RegExp(r'^hw_(\d+)$').firstMatch(batchId)?.group(1) ?? '',
    );
    final sid = int.tryParse(studentId);
    if (hwId == null || sid == null) {
      throw Exception('无效的作业或学生');
    }
    final generation = _generation;
    final detail = await _api.waiveStudentSpeak(
      homeworkId: hwId,
      studentId: sid,
    );
    if (generation != _generation) return detail;
    _upsertLocal(detail);
    notifyListeners();
    return detail;
  }

  Future<TeacherHomeworkBatch> assign({
    required DemoWordSet wordSet,
    required List<int> studentIds,
    String? title,
    Map<int, List<String>>? modesByStudent,
  }) async {
    final resolvedTitle = (title == null || title.trim().isEmpty)
        ? wordSet.title
        : title.trim();
    final generation = _generation;
    final batch = await _api.createTeacher(
      title: resolvedTitle,
      subtitle: wordSet.subtitle ?? '',
      studentIds: studentIds,
      words: wordSet.words,
      modesByStudent: modesByStudent,
    );
    if (generation != _generation) return batch;
    _active = [batch, ..._active.where((b) => b.id != batch.id)];
    _counts = TeacherHomeworkCounts(
      active: _counts.active + 1,
      doneRecent: _counts.doneRecent,
      doneOlder: _counts.doneOlder,
      pendingReview: _counts.pendingReview,
    );
    notifyListeners();
    return batch;
  }

  Future<void> deleteBatch(TeacherHomeworkBatch batch) async {
    final id = batch.serverHomeworkId;
    if (id == null) {
      throw Exception('无效的作业 ID');
    }
    final generation = _generation;
    await _api.deleteTeacher(id);
    if (generation != _generation) return;
    final wasActive = batch.status == TeacherHomeworkStatus.active;
    final inRecent = _doneRecent.any((b) => b.id == batch.id);
    final inOlder = _doneOlder.any((b) => b.id == batch.id);
    _active = _active.where((b) => b.id != batch.id).toList();
    _doneRecent = _doneRecent.where((b) => b.id != batch.id).toList();
    _doneOlder = _doneOlder.where((b) => b.id != batch.id).toList();
    _counts = TeacherHomeworkCounts(
      active: wasActive
          ? (_counts.active - 1).clamp(0, 1 << 30)
          : _counts.active,
      doneRecent: inRecent
          ? (_counts.doneRecent - 1).clamp(0, 1 << 30)
          : _counts.doneRecent,
      doneOlder: inOlder
          ? (_counts.doneOlder - 1).clamp(0, 1 << 30)
          : _counts.doneOlder,
      pendingReview:
          (_counts.pendingReview - batch.pendingReviewCount).clamp(0, 1 << 30),
    );
    _activeHasMore = _active.length < _counts.active;
    _doneRecentHasMore = _doneRecent.length < _counts.doneRecent;
    _doneOlderHasMore = _doneOlder.length < _counts.doneOlder;
    notifyListeners();
  }
}
