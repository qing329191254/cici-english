import 'dart:convert';

import '../config/api_config.dart';
import 'api_http.dart';
import 'auth_service.dart';

class TeacherAdjustRecord {
  const TeacherAdjustRecord({
    required this.id,
    required this.studentLabel,
    required this.delta,
    required this.title,
    required this.timeLabel,
    this.studentPoints,
  });

  final int id;
  final String studentLabel;
  final int delta;
  final String title;
  final String timeLabel;
  final int? studentPoints;
}

class TeacherAdjustPage {
  const TeacherAdjustPage({
    required this.items,
    required this.hasMore,
    required this.offset,
    required this.limit,
  });

  final List<TeacherAdjustRecord> items;
  final bool hasMore;
  final int offset;
  final int limit;
}

class TeacherPointsApiService {
  TeacherPointsApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<int?> adjust({
    String? username,
    int? userId,
    required int delta,
    required String title,
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final body = <String, dynamic>{
      'delta': delta,
      'title': title.trim(),
    };
    if (userId != null) {
      body['user_id'] = userId;
    } else if (username != null && username.trim().isNotEmpty) {
      body['username'] = username.trim();
    } else {
      throw ApiHttpException('请填写学生账号');
    }
    final response = await apiPost(
      token,
      ApiConfig.uri('/teacher/points/adjust'),
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['points'] as num?)?.toInt();
  }

  Future<TeacherAdjustPage> listAdjustments({
    int offset = 0,
    int limit = 20,
    String query = '',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final keyword = query.trim();
    final uri = ApiConfig.uri('/teacher/points/adjustments').replace(
      queryParameters: {
        'offset': '$offset',
        'limit': '$limit',
        if (keyword.isNotEmpty) 'q': keyword,
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return TeacherAdjustPage(
        items: const [],
        hasMore: false,
        offset: offset,
        limit: limit,
      );
    }
    final list = raw['items'];
    final items = <TeacherAdjustRecord>[];
    if (list is List) {
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final id = (item['id'] as num?)?.toInt();
        if (id == null) continue;
        final username = (item['student_username'] as String?)?.trim() ?? '';
        final nickname = (item['student_nickname'] as String?)?.trim() ?? '';
        final label = nickname.isNotEmpty && nickname != username
            ? '$nickname（$username）'
            : (username.isNotEmpty ? username : '学生');
        final createdRaw = item['created_at'] as String?;
        final at = createdRaw != null
            ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
            : DateTime.now();
        items.add(
          TeacherAdjustRecord(
            id: id,
            studentLabel: label,
            delta: (item['delta'] as num?)?.toInt() ?? 0,
            title: (item['title'] as String?)?.trim() ?? '积分调整',
            timeLabel: _formatTime(at),
          ),
        );
      }
    }
    return TeacherAdjustPage(
      items: items,
      hasMore: raw['has_more'] == true,
      offset: (raw['offset'] as num?)?.toInt() ?? offset,
      limit: (raw['limit'] as num?)?.toInt() ?? limit,
    );
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    if (now.year == local.year &&
        now.month == local.month &&
        now.day == local.day) {
      return '今天 $hh:$mm';
    }
    return '${local.month}/${local.day} $hh:$mm';
  }
}
