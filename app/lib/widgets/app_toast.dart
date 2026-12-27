import 'dart:async';

import 'package:flutter/material.dart';

/// 全站轻提示：居中悬浮胶囊，替代贴底通栏 SnackBar。
class AppToast {
  AppToast._();

  static OverlayEntry? _overlayEntry;
  static Timer? _overlayTimer;

  static void show(
    BuildContext context,
    String message, {
    Duration duration = const Duration(milliseconds: 1800),
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final scaffold = Scaffold.maybeOf(context);
    final route = ModalRoute.of(context);
    final pageCanShowSnackBar =
        messenger != null && scaffold != null && (route == null || route.isCurrent);
    if (pageCanShowSnackBar) {
      _removeOverlay();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          elevation: 0,
          backgroundColor: Colors.transparent,
          behavior: SnackBarBehavior.floating,
          padding: EdgeInsets.zero,
          margin: const EdgeInsets.fromLTRB(24, 0, 24, 64),
          duration: duration,
          dismissDirection: DismissDirection.down,
          content: Center(child: _ToastCapsule(message: message)),
        ),
      );
      return;
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _removeOverlay();
    // Scaffold 里的浮动 SnackBar 自己会避开键盘；Overlay 这条路要手动加上键盘高度。
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 24,
        right: 24,
        bottom: 64 + MediaQuery.viewInsetsOf(context).bottom,
        child: IgnorePointer(
          child: Center(child: _ToastCapsule(message: message)),
        ),
      ),
    );
    _overlayEntry = entry;
    overlay.insert(entry);
    _overlayTimer = Timer(duration, () {
      if (identical(_overlayEntry, entry)) _removeOverlay();
    });
  }

  static void _removeOverlay() {
    _overlayTimer?.cancel();
    _overlayTimer = null;
    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null && entry.mounted) entry.remove();
  }
}

class _ToastCapsule extends StatelessWidget {
  const _ToastCapsule({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    // 走 Overlay 兜底（如底部弹层里）时，Text 上面没有 Material，
    // Flutter 会给文字画黄色双下划线。包一层透明 Material 即可。
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xE61A1A1A),
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
