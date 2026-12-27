import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../data/demo_teacher_homework.dart';
import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import '../data/homework_modes.dart';
import '../data/word_entry_adapter.dart';
import 'api_http.dart';
import 'auth_service.dart';

class StudentHomeworkItem {
  const StudentHomeworkItem({
    required this.homeworkId,
    required this.done,
    required this.wordSet,
  });

  final int homeworkId;
  final bool done;
  final DemoWordSet wordSet;
}

class HomeworkSubmitResult {
  const HomeworkSubmitResult({
    required this.done,
    this.submitPointsDelta = 0,
    this.points,
  });

  final bool done;
  final int submitPointsDelta;
  final int? points;
}

class HomeworkApiService {
  HomeworkApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<List<StudentHomeworkItem>> listStudent() async {
    return parseStudentList(await fetchStudentListBody());
  }

  /// 学生 `/homework` 原文；学习目录缓存直接存它，读回来走同一个解析。
  Future<String> fetchStudentListBody() async {
    final token = await _requireToken();
    final response = await apiGet(token, ApiConfig.uri('/homework'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    return response.body;
  }

  static List<StudentHomeworkItem> parseStudentList(String body) {
    final raw = jsonDecode(body);
    if (raw is! List) return const [];
    final out = <StudentHomeworkItem>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id'] as num?;
      if (id == null) continue;
      out.add(
        StudentHomeworkItem(
          homeworkId: id.toInt(),
          done: item['done'] as bool? ?? false,
          wordSet: homeworkToWordSet(item),
        ),
      );
    }
    return out;
  }

  Future<TeacherHomeworkListPage> listTeacher({
    required String status,
    bool older = false,
    int limit = 20,
    int offset = 0,
    String? query,
    int? studentId,
    int? groupId,
  }) async {
    final token = await _requireToken();
    final params = <String, String>{
      'status': status,
      'older': older ? 'true' : 'false',
      'limit': '$limit',
      'offset': '$offset',
    };
    final q = query?.trim();
    if (q != null && q.isNotEmpty) {
      params['q'] = q;
    }
    if (studentId != null) {
      params['student_id'] = '$studentId';
    }
    if (groupId != null) {
      params['group_id'] = '$groupId';
    }
    final uri = ApiConfig.uri('/teacher/homework').replace(
      queryParameters: params,
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return const TeacherHomeworkListPage(
        items: [],
        total: 0,
        hasMore: false,
        counts: TeacherHomeworkCounts(),
      );
    }
    final itemsRaw = raw['items'];
    final items = <TeacherHomeworkBatch>[];
    if (itemsRaw is List) {
      for (final item in itemsRaw) {
        if (item is Map<String, dynamic>) {
          items.add(teacherHomeworkBatchFromJson(item));
        }
      }
    }
    final countsRaw = raw['counts'];
    final counts = countsRaw is Map<String, dynamic>
        ? TeacherHomeworkCounts(
            active: (countsRaw['active'] as num?)?.toInt() ?? 0,
            doneRecent: (countsRaw['done_recent'] as num?)?.toInt() ?? 0,
            doneOlder: (countsRaw['done_older'] as num?)?.toInt() ?? 0,
            pendingReview: (countsRaw['pending_review'] as num?)?.toInt() ?? 0,
          )
        : const TeacherHomeworkCounts();
    return TeacherHomeworkListPage(
      items: items,
      total: (raw['total'] as num?)?.toInt() ?? items.length,
      hasMore: raw['has_more'] as bool? ?? false,
      counts: counts,
    );
  }

  Future<TeacherHomeworkBatch> getTeacher(int homeworkId) async {
    final token = await _requireToken();
    final response = await apiGet(
      token,
      ApiConfig.uri('/teacher/homework/$homeworkId'),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return teacherHomeworkBatchFromJson(data);
  }

  Future<TeacherHomeworkBatch> createTeacher({
    required String title,
    required List<DemoWord> words,
    required List<int> studentIds,
    String subtitle = '',
    Map<int, List<String>>? modesByStudent,
  }) async {
    final token = await _requireToken();
    if (words.isEmpty) {
      throw ApiHttpException('词集不能为空');
    }
    if (studentIds.isEmpty) {
      throw ApiHttpException('请至少选择一名学生');
    }
    final recipients = <Map<String, dynamic>>[];
    for (final sid in studentIds) {
      final modes = modesByStudent?[sid];
      recipients.add({
        'student_id': sid,
        'modes': (modes == null || modes.isEmpty)
            ? [
                for (final m in const [
                  'cards',
                  'speak',
                  'meaningChoice',
                  'zhToEn',
                  'spelling',
                  'listenMeaning',
                  'exampleSpelling',
                ])
                  m,
              ]
            : modes,
      });
    }
    final body = <String, dynamic>{
      'title': title.trim(),
      'subtitle': subtitle.trim(),
      'recipients': recipients,
      'words': [for (final w in words) demoWordToEntryJson(w)],
    };
    final response = await apiPost(
      token,
      ApiConfig.uri('/teacher/homework'),
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return teacherHomeworkBatchFromJson(data);
  }

  Future<TeacherHomeworkBatch> waiveStudentSpeak({
    required int homeworkId,
    required int studentId,
  }) async {
    final token = await _requireToken();
    final response = await apiPost(
      token,
      ApiConfig.uri(
        '/teacher/homework/$homeworkId/students/$studentId/speak-waive',
      ),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return teacherHomeworkBatchFromJson(data);
  }

  Future<void> deleteTeacher(int homeworkId) async {
    final token = await _requireToken();
    final response = await apiDelete(
      token,
      ApiConfig.uri('/teacher/homework/$homeworkId'),
    );
    if (response.statusCode != 204 &&
        (response.statusCode < 200 || response.statusCode >= 300)) {
      throw ApiHttpException(parseApiDetail(response));
    }
  }

  Future<HomeworkSubmitResult> complete(int homeworkId) async {
    final token = await _requireToken();
    final response = await apiPost(
      token,
      ApiConfig.uri('/homework/$homeworkId/complete'),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return const HomeworkSubmitResult(done: true);
    }
    return HomeworkSubmitResult(
      done: raw['done'] as bool? ?? true,
      submitPointsDelta: (raw['submit_points_delta'] as num?)?.toInt() ?? 0,
      points: (raw['points'] as num?)?.toInt(),
    );
  }

  Future<StudentHomeworkItem> reportWordProgress({
    required int homeworkId,
    required String word,
    required String kind,
    bool? correct,
    int? score,
  }) async {
    final token = await _requireToken();
    final body = <String, dynamic>{
      'word': word.trim(),
      'kind': kind,
      'correct': ?correct,
      'score': ?score,
    };
    final response = await apiPost(
      token,
      ApiConfig.uri('/homework/$homeworkId/word-progress'),
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      throw ApiHttpException('练习结果同步失败');
    }
    final id = (raw['id'] as num?)?.toInt() ?? homeworkId;
    return StudentHomeworkItem(
      homeworkId: id,
      done: raw['done'] as bool? ?? false,
      wordSet: homeworkToWordSet(raw),
    );
  }

  Future<void> uncomplete(int homeworkId) async {
    final token = await _requireToken();
    final response = await apiPost(
      token,
      ApiConfig.uri('/homework/$homeworkId/uncomplete'),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
  }

  /// 作业跟读录音上传（供老师回听点评）。
  Future<void> submitSpeakRecording({
    required int homeworkId,
    required String word,
    required int aiScore,
    required List<int> audioBytes,
    String wordZh = '',
  }) async {
    final token = await _requireToken();
    if (audioBytes.isEmpty) {
      throw ApiHttpException('录音内容为空');
    }
    final request = http.MultipartRequest(
      'POST',
      ApiConfig.uri('/homework/$homeworkId/speak-submissions'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.fields['word'] = word.trim();
    request.fields['ai_score'] = aiScore.toString();
    if (wordZh.trim().isNotEmpty) {
      request.fields['word_zh'] = wordZh.trim();
    }
    request.files.add(
      http.MultipartFile.fromBytes(
        'audio',
        audioBytes,
        filename: 'audio.wav',
      ),
    );
    late final http.StreamedResponse streamed;
    try {
      streamed = await request.send().timeout(const Duration(seconds: 45));
    } catch (_) {
      throw ApiHttpException('无法连接服务器，请检查网络');
    }
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw ApiHttpException(
        _detailFromBody(body) ?? '录音提交失败（${streamed.statusCode}）',
      );
    }
  }

  static String? _detailFromBody(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String> _requireToken() async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    return token;
  }
}

TeacherHomeworkBatch teacherHomeworkBatchFromJson(Map<String, dynamic> json) {
  final id = (json['id'] as num).toInt();
  final words = json['words'];
  final summaryWordCount = (json['word_count'] as num?)?.toInt();
  final wordCount = summaryWordCount ?? (words is List ? words.length : 0);
  final title = (json['title'] as String?)?.trim().isNotEmpty == true
      ? (json['title'] as String).trim()
      : '作业';
  final subtitle = (json['subtitle'] as String?)?.trim() ?? '';
  final className = (json['class_name'] as String?)?.trim();
  final createdRaw = json['created_at'] as String?;
  final sentAt = createdRaw != null
      ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
      : DateTime.now();
  final recipients = json['recipients'];
  final students = <HomeworkStudentProgress>[];
  if (recipients is List) {
    for (final raw in recipients) {
      if (raw is! Map<String, dynamic>) continue;
      final sid = raw['student_id'] as num?;
      if (sid == null) continue;
      final nick = (raw['nickname'] as String?)?.trim();
      final uname = (raw['username'] as String?)?.trim() ?? '';
      final display = (nick != null && nick.isNotEmpty) ? nick : uname;
      final avatarId = (raw['avatar_id'] as String?)?.trim().isNotEmpty == true
          ? (raw['avatar_id'] as String).trim()
          : 'face_blue';
      final avatarUrl = (raw['avatar_url'] as String?)?.trim();
      final speakRaw = raw['speak_score'];
      final speakScore = speakRaw is num ? speakRaw.toDouble() : null;
      students.add(
        HomeworkStudentProgress(
          userId: sid.toString(),
          displayName: display.isNotEmpty ? display : sid.toString(),
          avatarId: avatarId,
          avatarUrl:
              avatarUrl != null && avatarUrl.isNotEmpty ? avatarUrl : null,
          completed: raw['done'] as bool? ?? false,
          speakScore: speakScore,
          recordingCount: (raw['recording_count'] as num?)?.toInt() ?? 0,
          pendingReviewCount:
              (raw['pending_review_count'] as num?)?.toInt() ?? 0,
          allowedModes: parseHomeworkModes(raw['allowed_modes']),
          masteredCount: (raw['mastered_count'] as num?)?.toInt() ?? 0,
          masteryWordCount: (raw['mastery_word_count'] as num?)?.toInt() ?? 0,
          speakUnpassedCount:
              (raw['speak_unpassed_count'] as num?)?.toInt() ?? 0,
        ),
      );
    }
  }
  final recipientCount = (json['recipient_count'] as num?)?.toInt();
  final completedCount = (json['completed_count'] as num?)?.toInt();
  final pendingReviewCount = (json['pending_review_count'] as num?)?.toInt();
  final avgSpeakRaw = json['avg_speak_score'];
  final avgSpeakScoreOverride =
      avgSpeakRaw is num ? avgSpeakRaw.toDouble() : null;
  final modesSummary = json.containsKey('modes_summary')
      ? parseHomeworkModes(json['modes_summary'])
      : (students.isNotEmpty
          ? {
              for (final s in students) ...s.allowedModes,
            }
          : <HomeworkMode>{});
  return TeacherHomeworkBatch(
    id: 'hw_$id',
    title: title,
    wordSetId: 'hw_$id',
    wordSetTitle: subtitle.isNotEmpty ? subtitle : title,
    wordCount: wordCount,
    sentAt: sentAt,
    students: students,
    subtitle: subtitle,
    className: className?.isNotEmpty == true ? className : null,
    recipientCountOverride:
        recipientCount ?? (students.isEmpty ? null : students.length),
    completedCountOverride: completedCount ??
        (students.isEmpty
            ? null
            : students.where((s) => s.completed).length),
    pendingReviewCountOverride: pendingReviewCount,
    avgSpeakScoreOverride: avgSpeakScoreOverride,
    modesSummary: modesSummary,
  );
}