import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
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
      throw Exception('请先登录');
    }
    return token;
  }

  Future<List<TeacherGroup>> listGroups() async {
    final token = await _token();
    final response = await http
        .get(
          ApiConfig.uri('/teacher/groups'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('分组列表加载失败');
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
    final response = await http
        .post(
          ApiConfig.uri('/teacher/groups'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'name': name.trim(),
            'member_ids': [
              for (final id in memberIds) int.tryParse(id),
            ].whereType<int>().toList(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response, '创建分组失败'));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('创建分组失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw Exception('创建分组失败');
    return group;
  }

  Future<TeacherGroup> renameGroup({
    required String groupId,
    required String name,
  }) async {
    final token = await _token();
    final response = await http
        .patch(
          ApiConfig.uri('/teacher/groups/$groupId'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'name': name.trim()}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response, '重命名失败'));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('重命名失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw Exception('重命名失败');
    return group;
  }

  Future<void> deleteGroup(String groupId) async {
    final token = await _token();
    final response = await http
        .delete(
          ApiConfig.uri('/teacher/groups/$groupId'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response, '删除分组失败'));
    }
  }

  Future<TeacherGroup> setMembers({
    required String groupId,
    required List<String> memberIds,
  }) async {
    final token = await _token();
    final response = await http
        .put(
          ApiConfig.uri('/teacher/groups/$groupId/members'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'member_ids': [
              for (final id in memberIds) int.tryParse(id),
            ].whereType<int>().toList(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response, '更新组员失败'));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('更新组员失败');
    }
    final group = _parseGroup(decoded);
    if (group == null) throw Exception('更新组员失败');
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

  String _errorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['detail'] is String) {
        return decoded['detail'] as String;
      }
    } catch (_) {}
    return fallback;
  }
}
