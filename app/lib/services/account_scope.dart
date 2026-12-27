import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本机和账号有关的数据按登录账号分开存，同一台设备换号不串数据。
class AccountScope {
  AccountScope._();

  static String? _owner;
  static final Set<String> _purged = {};

  /// 当前登录账号；未登录为 null。
  static String? get owner => _owner;

  static void enter(String username) {
    final trimmed = username.trim();
    _owner = trimmed.isEmpty ? null : trimmed;
    if (_owner != null) _purged.remove(_owner);
  }

  static void leave() => _owner = null;

  /// 当前账号下的存储键。
  static String key(String base) => keyFor(base, _owner);

  static String keyFor(String base, String? owner) => '${_prefixFor(owner)}$base';

  /// 编码后的账号里不会出现冒号，前缀之间不会互相包含。
  static String _prefixFor(String? owner) =>
      'acct:${owner == null ? '' : Uri.encodeComponent(owner)}:';

  /// 账号专属的文件目录，放不适合塞进 SharedPreferences 的大数据。
  /// 目录名用十六进制，避免账号里的 `..`、`*` 等字符逃出目录或在 Windows 上非法。
  static Future<Directory> filesDirFor(String owner) async {
    final root = await getApplicationSupportDirectory();
    final name = utf8
        .encode(owner)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final sep = Platform.pathSeparator;
    return Directory('${root.path}${sep}accounts$sep$name');
  }

  /// 本进程里已被 [purge] 的账号；迟到的后台写盘据此放弃，不把数据写回来。
  static bool isPurged(String owner) => _purged.contains(owner);

  /// 删掉某个账号在本机的全部数据（注销后用）。
  static Future<void> purge(String owner) async {
    _purged.add(owner);
    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefixFor(owner);
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(prefix)) await prefs.remove(key);
    }
    final dir = await filesDirFor(owner);
    if (await dir.exists()) await dir.delete(recursive: true);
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
