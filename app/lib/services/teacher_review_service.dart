import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart' show parseSpeakPassScore;
import '../models/teacher_review.dart';
import '../utils/signed_url_cache.dart';
import 'api_http.dart';
import 'auth_service.dart';

/// 老师点评队列：作业跟读录音（服务端 /teacher/reviews）。
class TeacherReviewService extends ChangeNotifier {
  TeacherReviewService._();

  static final TeacherReviewService instance = TeacherReviewService._();
  static const historyPageSize = 8;
  static const historyRecentDays = 30;
  /// 首页单 Tab 预览条数：3 条 + 底部「查看全部」一般不用滚。
  static const homePreviewCount = 3;

  final _auth = AuthService();
  List<TeacherReviewItem> _items = const [];
  var _loading = false;
  String? _loadError;
  String? _submitError;
  var _recordingChanged = false;

  /// 退出 / 换号时 +1；迟到返回的点评若代数变了就丢弃。
  int _generation = 0;

  List<TeacherReviewItem> get items => List.unmodifiable(_items);
  bool get isLoading => _loading;
  String? get loadError => _loadError;
  /// 最近一次提交被服务端以 400 拒绝时的原因（如学生积分不足）。
  String? get submitError => _submitError;
  /// 最近一次提交是否因学生已重新录音被拒。
  bool get recordingChanged => _recordingChanged;

  int get pendingCount =>
      _items.where((e) => e.status == TeacherReviewStatus.pending).length;

  int get doneCount =>
      _items.where((e) => e.status == TeacherReviewStatus.done).length;

  void resetLocalState() {
    _generation++;
    _items = const [];
    _loading = false;
    _loadError = null;
    _submitError = null;
    _recordingChanged = false;
    notifyListeners();
  }

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loading) return;
    if (_items.isNotEmpty && !force && _loadError == null) return;
    await refresh();
  }

  /// 点评提交后队列下一条：同学生优先，再同批次其他学生。
  TeacherReviewItem? nextPendingInQueue({
    required String batchId,
    required String afterStudentId,
    String? excludeId,
    bool includeIncompleteHomework = false,
  }) {
    final pending = itemsInBatch(
      batchId,
      status: TeacherReviewStatus.pending,
      includeIncompleteHomework: includeIncompleteHomework,
    );
    TeacherReviewItem? pick(Iterable<TeacherReviewItem> source) {
      for (final item in source) {
        if (excludeId != null && item.id == excludeId) continue;
        return item;
      }
      return null;
    }

    return pick(
          pending.where((e) => e.studentId == afterStudentId),
        ) ??
        pick(pending.where((e) => e.studentId != afterStudentId));
  }

  Future<void> refresh() async {
    final generation = _generation;
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) {
        throw ApiHttpException('请先登录');
      }
      final response = await apiGet(token, ApiConfig.uri('/teacher/reviews'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiHttpException(parseApiDetail(response));
      }
      if (generation != _generation) return;
      final raw = jsonDecode(response.body);
      if (raw is! List) {
        _items = const [];
      } else {
        // 同学生头像路径不变时复用旧签名，避免刷新列表头像闪一下。
        final prevAvatarByStudent = <String, String?>{
          for (final item in _items) item.studentId: item.studentAvatarUrl,
        };
        _items = [
          for (final item in raw)
            if (item is Map<String, dynamic>)
              _itemFromJson(
                item,
                previousAvatarUrl: prevAvatarByStudent['${item['student_id']}'],
              ),
        ];
      }
      _loadError = null;
    } catch (e) {
      if (generation != _generation) return;
      _loadError = e.toString();
      _items = const [];
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  TeacherReviewItem? byId(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  List<TeacherReviewItem> itemsInBatch(
    String batchId, {
    TeacherReviewStatus? status,
    String? studentId,
    bool includeIncompleteHomework = true,
  }) {
    return _items
        .where((e) {
          if (e.batchId != batchId) return false;
          if (status != null && e.status != status) return false;
          if (studentId != null && e.studentId != studentId) return false;
          if (!includeIncompleteHomework && !e.homeworkCompleted) {
            return false;
          }
          return true;
        })
        .toList()
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  List<TeacherReviewStudentGroup> studentGroupsInBatch(
    String batchId, {
    TeacherReviewStatus? status,
    bool includeIncompleteHomework = true,
  }) {
    final items = itemsInBatch(
      batchId,
      status: status,
      includeIncompleteHomework: includeIncompleteHomework,
    );
    final map = <String, List<TeacherReviewItem>>{};
    for (final item in items) {
      (map[item.studentId] ??= []).add(item);
    }
    final groups = <TeacherReviewStudentGroup>[];
    for (final entry in map.entries) {
      final list = entry.value
        ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
      final first = list.first;
      groups.add(
        TeacherReviewStudentGroup(
          batchId: batchId,
          batchTitle: first.batchTitle,
          studentId: first.studentId,
          studentName: first.studentName,
          studentAvatarId: first.studentAvatarId,
          studentAvatarUrl: first.studentAvatarUrl,
          homeworkCompleted: first.homeworkCompleted,
          spokenCount: first.spokenCount,
          homeworkWordCount: first.homeworkWordCount,
          items: List.unmodifiable(list),
        ),
      );
    }
    groups.sort((a, b) {
      final ap = a.hasPending ? 0 : 1;
      final bp = b.hasPending ? 0 : 1;
      if (ap != bp) return ap.compareTo(bp);
      return a.studentName.compareTo(b.studentName);
    });
    return groups;
  }

  TeacherReviewBatch? batchById(String batchId) {
    final items = itemsInBatch(batchId);
    if (items.isEmpty) return null;
    return _batchFromItems(batchId, items);
  }

  List<TeacherReviewBatch> batches({
    TeacherReviewStatus? status,
    bool onlyPending = false,
    String keyword = '',
  }) {
    final key = keyword.trim().toLowerCase();
    final byId = <String, List<TeacherReviewItem>>{};
    for (final item in _items) {
      if (onlyPending && !item.isPending) continue;
      if (status != null && item.status != status) continue;
      (byId[item.batchId] ??= []).add(item);
    }
    final result = <TeacherReviewBatch>[];
    for (final entry in byId.entries) {
      final batch = _batchFromItems(entry.key, entry.value);
      if (key.isNotEmpty) {
        final hitTitle = batch.title.toLowerCase().contains(key);
        final hitStudent = batch.studentPreview
            .any((s) => s.name.toLowerCase().contains(key));
        if (!hitTitle && !hitStudent) continue;
      }
      if (onlyPending && batch.pendingCount <= 0) continue;
      result.add(batch);
    }
    result.sort((a, b) => b.latestSubmittedAt.compareTo(a.latestSubmittedAt));
    return result;
  }

  TeacherReviewHistoryPage historyPage({
    required int recentLimit,
    required int olderLimit,
    int recentDays = historyRecentDays,
    String keyword = '',
  }) {
    final all = batches(keyword: keyword);
    final cutoff = DateTime.now().subtract(Duration(days: recentDays));
    final recent = <TeacherReviewBatch>[];
    final older = <TeacherReviewBatch>[];
    for (final batch in all) {
      if (batch.latestSubmittedAt.isAfter(cutoff)) {
        recent.add(batch);
      } else {
        older.add(batch);
      }
    }
    final recentShown = recent.take(recentLimit).toList();
    final olderShown = older.take(olderLimit).toList();
    return TeacherReviewHistoryPage(
      items: [...recentShown, ...olderShown],
      recentTotal: recent.length,
      olderTotal: older.length,
      recentShown: recentShown.length,
      olderShown: olderShown.length,
      recentDays: recentDays,
    );
  }

  Future<bool> submit({
    required String id,
    required String comment,
    required int pointsDelta,
    String? recordingVersion,
  }) async {
    _submitError = null;
    _recordingChanged = false;
    final current = byId(id);
    if (current == null || current.status == TeacherReviewStatus.done) {
      return false;
    }
    final generation = _generation;
    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) return false;
      final response = await apiPost(
        token,
        ApiConfig.uri('/teacher/reviews/$id'),
        body: {
          'comment': comment.trim(),
          'points_delta': pointsDelta,
          if (recordingVersion != null && recordingVersion.isNotEmpty)
            'recording_version': recordingVersion,
        },
      );
      if (generation != _generation) return false;
      if (response.statusCode == 409) {
        _recordingChanged = parseApiDetail(response).contains('重新录音');
        final latest =
            await apiGet(token, ApiConfig.uri('/teacher/reviews/$id'));
        if (generation != _generation) return false;
        if (latest.statusCode == 200) {
          final data = jsonDecode(latest.body);
          if (data is Map<String, dynamic>) {
            _replace(id, data);
            notifyListeners();
          }
        }
        return false;
      }
      if (response.statusCode == 400) {
        final data = jsonDecode(response.body);
        final detail = data is Map ? data['detail'] : null;
        if (detail is String && detail.trim().isNotEmpty) {
          _submitError = detail.trim();
        }
        return false;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        _replace(id, data);
      } else {
        final idx = _items.indexWhere((e) => e.id == id);
        if (idx >= 0) {
          _items = [
            ..._items.sublist(0, idx),
            _items[idx].copyWith(
              status: TeacherReviewStatus.done,
              comment: comment.trim(),
              pointsDelta: pointsDelta,
              reviewedAt: DateTime.now(),
            ),
            ..._items.sublist(idx + 1),
          ];
        }
      }
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _replace(String id, Map<String, dynamic> data) {
    final updated = _itemFromJson(
      data,
      previousAvatarUrl: byId(id)?.studentAvatarUrl,
    );
    _items = [
      for (final item in _items)
        if (item.id == id) updated else item,
    ];
  }

  TeacherReviewBatch _batchFromItems(
    String batchId,
    List<TeacherReviewItem> items,
  ) {
    final pending = items.where((e) => e.isPending).length;
    final done = items.length - pending;
    DateTime latest = items.first.submittedAt;
    for (final item in items) {
      if (item.submittedAt.isAfter(latest)) latest = item.submittedAt;
    }
    final previewMap =
        <String, ({String name, String avatarId, String? avatarUrl})>{};
    for (final item in items) {
      previewMap.putIfAbsent(
        item.studentId,
        () => (
          name: item.studentName,
          avatarId: item.studentAvatarId,
          avatarUrl: item.studentAvatarUrl,
        ),
      );
    }
    final pendingFromCompleted = items
        .where((e) => e.isPending && e.homeworkCompleted)
        .length;
    final pendingFromIncomplete = items
        .where((e) => e.isPending && !e.homeworkCompleted)
        .length;
    return TeacherReviewBatch(
      id: batchId,
      title: items.first.batchTitle,
      pendingCount: pending,
      doneCount: done,
      latestSubmittedAt: latest,
      studentPreview: previewMap.values.take(4).toList(),
      pendingFromCompleted: pendingFromCompleted,
      pendingFromIncomplete: pendingFromIncomplete,
    );
  }

  static TeacherReviewItem _itemFromJson(
    Map<String, dynamic> json, {
    String? previousAvatarUrl,
  }) {
    final statusRaw = (json['status'] as String?)?.trim() ?? 'pending';
    final status = statusRaw == 'done'
        ? TeacherReviewStatus.done
        : TeacherReviewStatus.pending;
    final submitted = DateTime.tryParse(json['submitted_at'] as String? ?? '') ??
        DateTime.now();
    final reviewed = DateTime.tryParse(json['reviewed_at'] as String? ?? '');
    final nextAvatarUrl = (json['student_avatar_url'] as String?)?.trim();
    return TeacherReviewItem(
      id: '${json['id']}',
      batchId: (json['batch_id'] as String?)?.trim().isNotEmpty == true
          ? (json['batch_id'] as String).trim()
          : 'hw_${json['homework_id'] ?? 0}',
      batchTitle: (json['batch_title'] as String?)?.trim().isNotEmpty == true
          ? (json['batch_title'] as String).trim()
          : '作业',
      studentId: '${json['student_id']}',
      studentName: (json['student_name'] as String?)?.trim().isNotEmpty == true
          ? (json['student_name'] as String).trim()
          : '学生',
      studentAvatarId:
          (json['student_avatar_id'] as String?)?.trim().isNotEmpty == true
              ? (json['student_avatar_id'] as String).trim()
              : 'face_blue',
      studentAvatarUrl: SignedUrlCache.preferStable(
        previousAvatarUrl,
        nextAvatarUrl,
      ),
      word: (json['word'] as String?)?.trim() ?? '',
      wordZh: (json['word_zh'] as String?)?.trim() ?? '',
      aiScore: (json['ai_score'] as num?)?.round() ?? 0,
      speakPassScore: parseSpeakPassScore(json['speak_pass_score']),
      speakPassed: json['speak_passed'] as bool? ??
          ((json['ai_score'] as num?) ?? 0) >=
              parseSpeakPassScore(json['speak_pass_score']),
      audioUrl: (json['audio_url'] as String?)?.trim(),
      recordingVersion: (json['recording_version'] as String?)?.trim(),
      submittedAt: submitted,
      status: status,
      homeworkWordCount: (json['homework_word_count'] as num?)?.toInt() ?? 0,
      spokenCount: (json['spoken_count'] as num?)?.toInt() ?? 0,
      homeworkCompleted: json['homework_completed'] as bool? ?? false,
      comment: (json['comment'] as String?)?.trim(),
      pointsDelta: (json['points_delta'] as num?)?.toInt(),
      reviewedAt: reviewed,
    );
  }
}
