/// 后端 API 根地址（不含尾斜杠）。
/// 本地调试可临时改为 `http://10.0.2.2:8000`（Android 模拟器访问本机）。
class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    // 备案已通过，走域名 HTTPS（旧版 IP 包仍可访问，服务器保留 IP 入口）。
    defaultValue: 'https://cicilongkou.cn',
  );

  static const String apiPrefix = '/api/v1';

  static Uri uri(String path) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$apiPrefix$normalized');
  }
}
