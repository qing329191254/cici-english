import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 游戏音效开关（设置页 ↔ 消消乐 / 爆破等）。
class GameSoundSettings extends ChangeNotifier {
  GameSoundSettings._();
  static final GameSoundSettings instance = GameSoundSettings._();

  static const _keySfx = 'game_sfx_enabled';

  var _sfxEnabled = true;
  var _loaded = false;

  bool get sfxEnabled => _sfxEnabled;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _sfxEnabled = prefs.getBool(_keySfx) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setSfxEnabled(bool value) async {
    if (_sfxEnabled == value) return;
    _sfxEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySfx, value);
  }
}
