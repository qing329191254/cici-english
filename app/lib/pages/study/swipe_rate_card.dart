import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

enum SwipeRateAction { known, unknown, fuzzy, mastered }

/// 滑动评分：右滑认识、左滑不认识、下滑模糊、上滑已掌握。
class SwipeRateCardController {
  _SwipeRateCardState? _state;

  bool get isBusy => _state?._dismissing ?? false;

  Future<bool> dismissKnown() =>
      _state?._dismiss(SwipeRateAction.known) ?? Future<bool>.value(false);

  Future<bool> dismissUnknown() =>
      _state?._dismiss(SwipeRateAction.unknown) ?? Future<bool>.value(false);

  Future<bool> dismissFuzzy() =>
      _state?._dismiss(SwipeRateAction.fuzzy) ?? Future<bool>.value(false);

  Future<bool> dismissMastered() =>
      _state?._dismiss(SwipeRateAction.mastered) ?? Future<bool>.value(false);
}

class SwipeRateCard extends StatefulWidget {
  const SwipeRateCard({
    super.key,
    required this.child,
    required this.onKnown,
    required this.onUnknown,
    required this.onFuzzy,
    required this.onMastered,
    this.onTap,
    this.controller,
  });

  final Widget child;
  final VoidCallback onKnown;
  final VoidCallback onUnknown;
  final VoidCallback onFuzzy;
  final VoidCallback onMastered;
  final VoidCallback? onTap;
  final SwipeRateCardController? controller;

  @override
  State<SwipeRateCard> createState() => _SwipeRateCardState();
}

class _SwipeRateCardState extends State<SwipeRateCard>
    with SingleTickerProviderStateMixin {
  static const _hThreshold = 110.0;
  static const _vThreshold = 96.0;

  Offset _offset = Offset.zero;
  late final AnimationController _anim;
  Animation<Offset>? _fly;
  var _dismissing = false;
  var _dragging = false;
  /// null=未锁定；true=横向；false=纵向。
  bool? _lockHorizontal;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        final fly = _fly;
        if (fly != null) {
          setState(() => _offset = fly.value);
        }
      });
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(covariant SwipeRateCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) {
      widget.controller?._state = null;
    }
    _anim.dispose();
    super.dispose();
  }

  double get _hProgress => (_offset.dx / _hThreshold).clamp(-1.0, 1.0);

  double get _downProgress {
    if (_offset.dy <= 0) return 0;
    return (_offset.dy / _vThreshold).clamp(0.0, 1.0);
  }

  double get _upProgress {
    if (_offset.dy >= 0) return 0;
    return (-_offset.dy / _vThreshold).clamp(0.0, 1.0);
  }

  double get _angle => (_offset.dx / 420).clamp(-0.28, 0.28);

  Future<void> _animateTo(
    Offset target, {
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
  }) async {
    final begin = _offset;
    _fly = Tween<Offset>(begin: begin, end: target).animate(
      CurvedAnimation(parent: _anim, curve: curve),
    );
    _anim.duration = duration;
    _anim.reset();
    await _anim.forward();
    _fly = null;
  }

  Future<bool> _dismiss(SwipeRateAction action) async {
    if (_dismissing || !mounted) return false;
    _dismissing = true;
    _dragging = false;
    final size = MediaQuery.sizeOf(context);
    final Offset end = switch (action) {
      SwipeRateAction.known => Offset(size.width * 1.25, _offset.dy - 36),
      SwipeRateAction.unknown => Offset(-size.width * 1.25, _offset.dy + 36),
      SwipeRateAction.fuzzy => Offset(_offset.dx * 0.2, size.height * 0.85),
      SwipeRateAction.mastered => Offset(_offset.dx * 0.2, -size.height * 0.85),
    };
    await _animateTo(
      end,
      duration: const Duration(milliseconds: 260),
    );
    if (!mounted) return false;
    switch (action) {
      case SwipeRateAction.known:
        widget.onKnown();
      case SwipeRateAction.unknown:
        widget.onUnknown();
      case SwipeRateAction.fuzzy:
        widget.onFuzzy();
      case SwipeRateAction.mastered:
        widget.onMastered();
    }
    return true;
  }

  Future<void> _snapBack() async {
    await _animateTo(
      Offset.zero,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
    );
    if (mounted) {
      setState(() {
        _offset = Offset.zero;
        _lockHorizontal = null;
      });
    }
  }

  void _onDragStart(DragStartDetails _) {
    if (_dismissing) return;
    _dragging = true;
    _lockHorizontal = null;
    _anim.stop();
    _fly = null;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_dismissing || !_dragging) return;
    var dx = details.delta.dx;
    var dy = details.delta.dy;

    // 手势锁定：避免斜向同时触发左右 / 上下
    if (_lockHorizontal == null) {
      final ax = _offset.dx.abs() + dx.abs();
      final ay = _offset.dy.abs() + dy.abs();
      if (ax > 12 || ay > 12) {
        _lockHorizontal = ax >= ay;
      }
    }
    if (_lockHorizontal == true) {
      dy = 0;
    } else if (_lockHorizontal == false) {
      dx = 0;
    }

    setState(() {
      _offset += Offset(dx, dy);
      if (_lockHorizontal == true) {
        _offset = Offset(_offset.dx, 0);
      } else if (_lockHorizontal == false) {
        _offset = Offset(0, _offset.dy.clamp(-220.0, 220.0));
      } else {
        _offset = Offset(
          _offset.dx,
          _offset.dy.clamp(-220.0, 220.0),
        );
      }
    });
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_dismissing || !_dragging) return;
    _dragging = false;
    final vx = details.velocity.pixelsPerSecond.dx;
    final vy = details.velocity.pixelsPerSecond.dy;
    final horizontal = _lockHorizontal ?? _offset.dx.abs() >= _offset.dy.abs();

    if (horizontal) {
      final shouldKnow = _offset.dx > _hThreshold || vx > 900;
      final shouldUnknown = _offset.dx < -_hThreshold || vx < -900;
      if (shouldKnow) {
        await _dismiss(SwipeRateAction.known);
        return;
      }
      if (shouldUnknown) {
        await _dismiss(SwipeRateAction.unknown);
        return;
      }
    } else {
      final shouldFuzzy = _offset.dy > _vThreshold || vy > 900;
      final shouldMastered = _offset.dy < -_vThreshold || vy < -900;
      if (shouldFuzzy) {
        await _dismiss(SwipeRateAction.fuzzy);
        return;
      }
      if (shouldMastered) {
        await _dismiss(SwipeRateAction.mastered);
        return;
      }
    }
    await _snapBack();
  }

  @override
  Widget build(BuildContext context) {
    final hProgress = _hProgress;
    final knownOpacity = hProgress > 0 ? hProgress : 0.0;
    final unknownOpacity = hProgress < 0 ? -hProgress : 0.0;
    final fuzzyOpacity = _downProgress;
    final masteredOpacity = _upProgress;

    return GestureDetector(
      onTap: _dismissing || _dragging ? null : widget.onTap,
      onPanStart: _onDragStart,
      onPanUpdate: _onDragUpdate,
      onPanEnd: _onDragEnd,
      child: Transform.translate(
        offset: _offset,
        child: Transform.rotate(
          angle: _angle,
          child: Stack(
            children: [
              widget.child,
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: Opacity(
                            opacity: knownOpacity,
                            child: Transform.rotate(
                              angle: -0.22,
                              child: const _SwipeStamp(
                                label: '认识',
                                color: Color(0xFF4EBEB2),
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.topRight,
                          child: Opacity(
                            opacity: unknownOpacity,
                            child: Transform.rotate(
                              angle: 0.22,
                              child: const _SwipeStamp(
                                label: '不认识',
                                color: Color(0xFFF07A9F),
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.topCenter,
                          child: Opacity(
                            opacity: fuzzyOpacity,
                            child: const _SwipeStamp(
                              label: '模糊',
                              color: Color(0xFFF0A85C),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Opacity(
                            opacity: masteredOpacity,
                            child: const _SwipeStamp(
                              label: '已掌握',
                              color: Color(0xFF5B84EA),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwipeStamp extends StatelessWidget {
  const _SwipeStamp({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 3),
        borderRadius: BorderRadius.circular(8),
        color: color.withValues(alpha: 0.08),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w900,
          fontSize: 22,
          letterSpacing: 1.2,
          height: 1,
        ),
      ),
    );
  }
}

class SwipeHintText extends StatelessWidget {
  const SwipeHintText({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text(
      '右滑认识 · 左滑不认识 · 下滑模糊 · 上滑已掌握',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: AppTheme.muted,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
