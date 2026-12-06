/// 后端 API 根地址（不含尾斜杠）。
/// 本地调试可临时改为 `http://10.0.2.2:8000`（Android 模拟器访问本机）。
class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    // 备案通过前用 IP；通过后改为 http://cicilongkou.cn
    defaultValue: 'http://120.27.15.145',
  );

  static const String apiPrefix = '/api/v1';

  static Uri uri(String path) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$apiPrefix$normalized');
  }
}
