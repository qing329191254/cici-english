import 'dart:convert';

import 'package:http/http.dart' as http;

import 'session_guard.dart';

class ApiHttpException implements Exception {
  ApiHttpException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

String parseApiDetail(http.Response response) {
  try {
    final data = jsonDecode(response.body);
    if (data is Map && data['detail'] is String) {
      return data['detail'] as String;
    }
    if (data is Map && data['detail'] is List) {
      final list = data['detail'] as List;
      if (list.isNotEmpty) {
        final first = list.first;
        if (first is Map && first['msg'] is String) {
          return first['msg'] as String;
        }
      }
    }
  } catch (_) {}
  if (response.statusCode == 401) {
    return '登录已失效，请重新登录';
  }
  return '请求失败（${response.statusCode}）';
}

Future<void> _handleUnauthorizedIfNeeded(
  http.Response response,
  String token,
) async {
  if (response.statusCode != 401) return;
  await SessionGuard.onUnauthorized(
    detail: parseApiDetail(response),
    requestToken: token,
  );
}

Future<http.Response> apiGet(String token, Uri uri) async {
  return _withAuth(
    token,
    () => http.get(uri, headers: _headers(token)),
  );
}

Future<http.Response> apiPost(
  String token,
  Uri uri, {
  Object? body,
}) async {
  return _withAuth(
    token,
    () => http.post(
      uri,
      headers: _headers(token),
      body: body == null ? null : jsonEncode(body),
    ),
  );
}

Future<http.Response> apiPatch(
  String token,
  Uri uri, {
  Object? body,
}) async {
  return _withAuth(
    token,
    () => http.patch(
      uri,
      headers: _headers(token),
      body: body == null ? null : jsonEncode(body),
    ),
  );
}

Future<http.Response> apiPut(
  String token,
  Uri uri, {
  Object? body,
}) async {
  return _withAuth(
    token,
    () => http.put(
      uri,
      headers: _headers(token),
      body: body == null ? null : jsonEncode(body),
    ),
  );
}

Future<http.Response> apiDelete(String token, Uri uri) async {
  return _withAuth(
    token,
    () => http.delete(uri, headers: _headers(token)),
  );
}

/// multipart 上传（如头像）；[fileField] 为表单字段名，后端默认为 `file`。
Future<http.Response> apiMultipart(
  String token,
  Uri uri, {
  required String fileField,
  required String filePath,
  String method = 'POST',
}) async {
  if (token.isEmpty) {
    throw ApiHttpException('请先登录');
  }
  try {
    final request = http.MultipartRequest(method, uri);
    request.headers['Authorization'] = 'Bearer $token';
    request.files.add(await http.MultipartFile.fromPath(fileField, filePath));
    final streamed =
        await request.send().timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);
    await _handleUnauthorizedIfNeeded(response, token);
    return response;
  } on ApiHttpException {
    rethrow;
  } catch (_) {
    throw ApiHttpException('无法连接服务器，请检查网络');
  }
}

Map<String, String> _headers(String token) => {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };

Future<http.Response> _withAuth(
  String token,
  Future<http.Response> Function() call,
) async {
  if (token.isEmpty) {
    throw ApiHttpException('请先登录');
  }
  try {
    final response = await call().timeout(const Duration(seconds: 20));
    await _handleUnauthorizedIfNeeded(response, token);
    return response;
  } on ApiHttpException {
    rethrow;
  } catch (_) {
    throw ApiHttpException('无法连接服务器，请检查网络');
  }
}
