import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Flutter → Unity 小游戏桥。
/// Unity Android Library / Activity 打好后，把 [androidActivity] 改成真实类名即可。
class UnityGameLauncher {
  UnityGameLauncher._();

  static const _channel = MethodChannel('cici.english/unity_game');

  /// Unity 导出的 Android Activity（导出后填写）
  static const androidActivity = 'com.cici.english.unity.MatchyActivity';

  /// 是否已接入可启动的 Unity 构建。未接入时返回 false，由 UI 回退到 Flutter 版。
  static bool get isUnityBuildReady => false;

  static Future<bool> openMatchy() async {
    if (!isUnityBuildReady) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final ok = await _channel.invokeMethod<bool>('openMatchy', {
          'activity': androidActivity,
        });
        return ok ?? false;
      }
      // iOS：UnityFramework 接入后再开
      return false;
    } catch (_) {
      return false;
    }
  }
}
