import 'dart:convert';

import '../config/api_config.dart';
import 'api_http.dart';
import 'auth_service.dart';

class TeacherGroup {
  const TeacherGroup({
    required this.id,
    required this.name,
    required this.memberIds,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final List<String> memberIds;
  final int sortOrder;

  TeacherGroup copyWith({
    String? name,
    List<String>? memberIds,
    int? sortOrder,
  }) {
    return TeacherGroup(
      id: id,
      name: name ?? this.name,
      memberIds: memberIds ?? this.memberIds,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

class TeacherGroupsApiService {
  TeacherGroupsApiService._();
  static final TeacherGroupsApiService instance = TeacherGroupsApiService._();

  final AuthService _auth = AuthService();

  Future<String> _token() async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    return token;
  }

  Future<List<TeacherGroup>> listGroups() async {
    final token = await _token();
    final response = await apiGet(token, ApiConfig.uri('/teacher/groups'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(
        parseApiDetail(response),
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    final out = <TeacherGroup>[];
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) continue;
      final parsed = _parseGroup(item);
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  Future<TeacherGroup> createGroup({
    required String name,
    List<String> memberIds = const [],
  }) async {
    final token = await _token();
    final response = await apiPost(
      token,
      ApiConfig.uri('/teacher/groups'),
      body: {
        'name': name.trim(),
        'member_ids': [
          for (final id in memberIds) int.tryParse(id),
        ].whereType<int>().toList(),
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(
        parseApiDetail(response),
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw ApiHttpException('创建分组失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw ApiHttpException('创建分组失败');
    return group;
  }

  Future<TeacherGroup> renameGroup({
    required String groupId,
    required String name,
  }) async {
    final token = await _token();
    final response = await apiPatch(
      token,
      ApiConfig.uri('/teacher/groups/$groupId'),
      body: {'name': name.trim()},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(
        parseApiDetail(response),
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw ApiHttpException('重命名失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw ApiHttpException('重命名失败');
    return group;
  }

  Future<void> deleteGroup(String groupId) async {
    final token = await _token();
    final response = await apiDelete(
      token,
      ApiConfig.uri('/teacher/groups/$groupId'),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(
        parseApiDetail(response),
        statusCode: response.statusCode,
      );
    }
  }

  Future<TeacherGroup> setMembers({
    required String groupId,
    required List<String> memberIds,
  }) async {
    final token = await _token();
    final response = await apiPut(
      token,
      ApiConfig.uri('/teacher/groups/$groupId/members'),
      body: {
        'member_ids': [
          for (final id in memberIds) int.tryParse(id),
        ].whereType<int>().toList(),
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(
        parseApiDetail(response),
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw ApiHttpException('更新组员失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw ApiHttpException('更新组员失败');
    return group;
  }

  TeacherGroup? _parseGroup(Map<String, dynamic> item) {
    final id = item['id'];
    final name = (item['name'] as String?)?.trim() ?? '';
    if (id == null || name.isEmpty) return null;
    final rawMembers = item['member_ids'];
    final memberIds = <String>[];
    if (rawMembers is List) {
      for (final m in rawMembers) {
        if (m == null) continue;
        memberIds.add(m.toString());
      }
    }
    return TeacherGroup(
      id: id.toString(),
      name: name,
      memberIds: memberIds,
      sortOrder: (item['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}
