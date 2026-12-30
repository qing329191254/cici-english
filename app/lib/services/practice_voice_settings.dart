import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PracticeVoiceGender { female, male }

enum PracticeVoiceAccent { us, uk, global }

/// 发音偏好：男/女 × 美/英/全球。
class PracticeVoiceSettings extends ChangeNotifier {
  PracticeVoiceSettings._();
  static final PracticeVoiceSettings instance = PracticeVoiceSettings._();

  static const _keyGender = 'practice_voice_gender';
  static const _keyAccent = 'practice_voice_accent';
  static const _keyAutoSpeak = 'practice_voice_auto_speak';

  PracticeVoiceGender _gender = PracticeVoiceGender.female;
  /// 默认：女音 × 英式，和教材常用的英式音标一致。
  PracticeVoiceAccent _accent = PracticeVoiceAccent.uk;
  var _autoSpeak = true;
  var _loaded = false;

  PracticeVoiceGender get gender => _gender;
  PracticeVoiceAccent get accent => _accent;
  /// 全球音读法接近美音，音标也按美式显示。
  bool get prefersUsIpa => _accent != PracticeVoiceAccent.uk;
  /// 对话里 AI 回复是否自动播报
  bool get autoSpeak => _autoSpeak;

  String get genderLabel => switch (_gender) {
        PracticeVoiceGender.female => '女音',
        PracticeVoiceGender.male => '男音',
      };

  String get accentLabel => switch (_accent) {
        PracticeVoiceAccent.us => '美式',
        PracticeVoiceAccent.uk => '英式',
        PracticeVoiceAccent.global => '全球',
      };

  /// 与服务端音色对应的展示名。
  String get voiceName => switch ((_gender, _accent)) {
        (PracticeVoiceGender.female, PracticeVoiceAccent.us) => 'Myra',
        (PracticeVoiceGender.male, PracticeVoiceAccent.us) => 'Kevin',
        (PracticeVoiceGender.female, PracticeVoiceAccent.uk) => 'Stokie',
        (PracticeVoiceGender.male, PracticeVoiceAccent.uk) => 'Tobias',
        (PracticeVoiceGender.female, PracticeVoiceAccent.global) => 'Lisa',
        (PracticeVoiceGender.male, PracticeVoiceAccent.global) => 'Tim',
      };

  String get summaryLabel => '$genderLabel · $accentLabel · $voiceName';

  @visibleForTesting
  void resetForTest() {
    _gender = PracticeVoiceGender.female;
    _accent = PracticeVoiceAccent.uk;
    _autoSpeak = true;
    _loaded = false;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final genderName = prefs.getString(_keyGender);
    final accentName = prefs.getString(_keyAccent);
    _gender = PracticeVoiceGender.values.firstWhere(
      (e) => e.name == genderName,
      orElse: () => PracticeVoiceGender.female,
    );
    _accent = PracticeVoiceAccent.values.firstWhere(
      (e) => e.name == accentName,
      orElse: () => PracticeVoiceAccent.uk,
    );
    _autoSpeak = prefs.getBool(_keyAutoSpeak) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setAutoSpeak(bool value) async {
    if (_autoSpeak == value) return;
    _autoSpeak = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoSpeak, value);
  }

  Future<void> toggleAutoSpeak() => setAutoSpeak(!_autoSpeak);

  Future<void> setGender(PracticeVoiceGender value) async {
    if (_gender == value) return;
    _gender = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyGender, value.name);
  }

  Future<void> setAccent(PracticeVoiceAccent value) async {
    if (_accent == value) return;
    _accent = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAccent, value.name);
  }
}
