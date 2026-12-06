import 'package:flutter/services.dart';

/// 星词突击等横屏局：进出时统一锁方向，避免各页各写一套。
class OrientationLock {
  OrientationLock._();

  /// 每次切横/竖屏递增；过期的竖屏重试看到代次变化就停，避免盖住新开的横屏局。
  static int _epoch = 0;

  static Future<void> toLandscape() async {
    final token = ++_epoch;
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {}
    if (token != _epoch) return;
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {}
  }

  /// 单次尝试拉回竖屏。安卓横屏页刚结束时，直接只设 portrait 常不旋转，
  /// 所以先短暂放开再锁竖屏。
  static Future<void> toPortraitOnce({int? token}) async {
    final t = token ?? _epoch;
    if (t != _epoch) return;
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
    if (t != _epoch) return;
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (t != _epoch) return;
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } catch (_) {}
  }

  /// 路由 pop 后补锁竖屏；次数精简，避免退出后干等很久才转过来。
  /// 若中途又开了横屏局（toLandscape），代次变化会取消后续重试。
  static Future<void> toPortraitWithRetry() async {
    final token = ++_epoch;
    const delays = <int>[0, 180, 450];
    for (final ms in delays) {
      if (token != _epoch) return;
      if (ms > 0) {
        await Future<void>.delayed(Duration(milliseconds: ms));
        if (token != _epoch) return;
      }
      await toPortraitOnce(token: token);
    }
  }
}
