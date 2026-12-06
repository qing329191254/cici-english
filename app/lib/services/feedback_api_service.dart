import 'dart:convert';

import '../config/api_config.dart';
import 'api_http.dart';
import 'auth_service.dart';

class FeedbackApiService {
  FeedbackApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<void> submit(String content) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final text = content.trim();
    if (text.isEmpty) {
      throw ApiHttpException('反馈内容不能为空');
    }
    final response = await apiPost(
      token,
      ApiConfig.uri('/feedback'),
      body: {'content': text},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    jsonDecode(response.body);
  }
}