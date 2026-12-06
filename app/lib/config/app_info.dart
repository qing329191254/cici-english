import 'package:package_info_plus/package_info_plus.dart';

/// 与安装包真实版本同步（优先 [PackageInfo]，失败则回退到 pubspec 默认值）。
class AppInfo {
  static String versionName = '1.0.0';
  static String buildNumber = '1';
  static bool _loaded = false;

  static String get aboutSubtitle => '版本 $versionName';

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) {
        versionName = info.version.trim();
      }
      if (info.buildNumber.trim().isNotEmpty) {
        buildNumber = info.buildNumber.trim();
      }
    } catch (_) {
      // 保留默认值
    }
    _loaded = true;
  }
}
