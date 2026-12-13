import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 游戏声音总开关（设置页 ↔ 消消乐 / 爆破等的音效 + 背景音乐）。
class GameSoundSettings extends ChangeNotifier {
  GameSoundSettings._();
  static final GameSoundSettings instance = GameSoundSettings._();

  static const _keySfx = 'game_sfx_enabled';

  var _enabled = true;
  var _loaded = false;

  /// 音效与背景音乐是否都开启。
  bool get enabled => _enabled;

  /// 兼容旧调用名。
  bool get sfxEnabled => _enabled;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_keySfx) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySfx, value);
  }

  /// 兼容旧调用名。
  Future<void> setSfxEnabled(bool value) => setEnabled(value);
}
