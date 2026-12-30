import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart' show kDefaultSpeakPassScore;
import 'api_http.dart';
import 'auth_service.dart';

/// 全平台共用的跟读过关分。薄弱词本和评分颜色都按它判断。
class SpeakPassScore extends ValueNotifier<int> {
  SpeakPassScore._() : super(kDefaultSpeakPassScore);
  static final SpeakPassScore instance = SpeakPassScore._();

  static const _prefsKey = 'speak_pass_score';
  var _version = 0;

  /// 记下接口返回的过关分；缺失或越界时忽略。
  void update(Object? raw) {
    if (raw is! num || raw < 1 || raw > 100) return;
    _version++;
    final next = raw.round();
    value = next;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setInt(_prefsKey, next))
        .ignore();
  }

  /// 先用本机记下的值，再向服务端取最新值；取不到时保留当前值。
  Future<void> refresh() async {
    final start = _version;
    try {
      if (start == 0) {
        final saved = (await SharedPreferences.getInstance()).getInt(_prefsKey);
        if (_version == 0 && saved != null && saved >= 1 && saved <= 100) {
          value = saved;
        }
      }
      final token = (await AuthService().restoreSession())?.token;
      if (token == null || token.isEmpty) return;
      final response = await apiGet(token, ApiConfig.uri('/speech/pass-score'));
      if (response.statusCode != 200 || _version != start) return;
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) update(data['speak_pass_score']);
    } catch (_) {
      // 离线时沿用已知的过关分。
    }
  }

  @visibleForTesting
  void resetForTest() {
    _version = 0;
    value = kDefaultSpeakPassScore;
  }
}
