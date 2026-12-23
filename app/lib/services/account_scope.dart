import 'package:shared_preferences/shared_preferences.dart';

/// 本机和账号有关的数据按登录账号分开存，同一台设备换号不串数据。
class AccountScope {
  AccountScope._();

  static String? _owner;

  /// 当前登录账号；未登录为 null。
  static String? get owner => _owner;

  static void enter(String username) {
    final trimmed = username.trim();
    _owner = trimmed.isEmpty ? null : trimmed;
  }

  static void leave() => _owner = null;

  /// 当前账号下的存储键。
  static String key(String base) => keyFor(base, _owner);

  static String keyFor(String base, String? owner) => '${_prefixFor(owner)}$base';

  /// 编码后的账号里不会出现冒号，前缀之间不会互相包含。
  static String _prefixFor(String? owner) =>
      'acct:${owner == null ? '' : Uri.encodeComponent(owner)}:';

  /// 删掉某个账号在本机的全部数据（注销后用）。
  static Future<void> purge(String owner) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefixFor(owner);
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(prefix)) await prefs.remove(key);
    }
  }

  /// 升级前不分账号存的旧数据分不清是谁的，直接丢弃，不归给下一个登录的人。
  static Future<void> dropLegacy(
    SharedPreferences prefs,
    Iterable<String> keys, {
    String? keyPrefix,
  }) async {
    for (final key in keys) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
    if (keyPrefix == null) return;
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(keyPrefix)) await prefs.remove(key);
    }
  }
}
