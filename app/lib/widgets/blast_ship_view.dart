import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'profile_avatar.dart';

/// Blast 四人飞船皮肤（原色相莫兰迪柔版）
enum BlastShipSkin {
  mint, // 青绿
  coral, // 珊瑚橙
  azure, // 天空蓝
  violet, // 葡萄紫
}

extension BlastShipSkinX on BlastShipSkin {
  static BlastShipSkin forSeat(int index) {
    const all = BlastShipSkin.values;
    return all[index.clamp(0, all.length - 1) % all.length];
  }

  String get label => switch (this) {
        BlastShipSkin.mint => '薄荷绿',
        BlastShipSkin.coral => '珊瑚橙',
        BlastShipSkin.azure => '天空蓝',
        BlastShipSkin.violet => '葡萄紫',
      };

  BlastShipPalette get palette => switch (this) {
        BlastShipSkin.mint => const BlastShipPalette(
            body: Color(0xFF4EC8B4),
            bodyMid: Color(0xFF3EB09E),
            bodyDeep: Color(0xFF2E8A7A),
            rim: Color(0xFF267066),
            panel: Color(0xFF7EE0D0),
            panelDeep: Color(0xFF3AA898),
            cockpit: Color(0xFFA8E8F0),
            accent: Color(0xFFF5C0D4),
            metal: Color(0xFF4A5560),
            metalLight: Color(0xFF7A8694),
          ),
        BlastShipSkin.coral => const BlastShipPalette(
            body: Color(0xFFF08A68),
            bodyMid: Color(0xFFE07A60),
            bodyDeep: Color(0xFFC05A48),
            rim: Color(0xFF9F4A3A),
            panel: Color(0xFFF0B060),
            panelDeep: Color(0xFFD0705C),
            cockpit: Color(0xFFFFEDE0),
            accent: Color(0xFFFFE9C8),
            metal: Color(0xFF4A5560),
            metalLight: Color(0xFF7A8694),
          ),
        BlastShipSkin.azure => const BlastShipPalette(
            body: Color(0xFF5B84EA),
            bodyMid: Color(0xFF4A78E0),
            bodyDeep: Color(0xFF3E5CB8),
            rim: Color(0xFF3250A0),
            panel: Color(0xFF8EC4F5),
            panelDeep: Color(0xFF4A72D0),
            cockpit: Color(0xFFD6E8FF),
            accent: Color(0xFFF5C0D4),
            metal: Color(0xFF4A5560),
            metalLight: Color(0xFF7A8694),
          ),
        BlastShipSkin.violet => const BlastShipPalette(
            body: Color(0xFF9B7AE8),
            bodyMid: Color(0xFF8A6AE0),
            bodyDeep: Color(0xFF6A50B8),
            rim: Color(0xFF5440A0),
            panel: Color(0xFFC4A8F0),
            panelDeep: Color(0xFF7A60C8),
            cockpit: Color(0xFFEDE4FF),
            accent: Color(0xFFF5C0D4),
            metal: Color(0xFF4A5560),
            metalLight: Color(0xFF7A8694),
          ),
      };
}

class BlastShipPalette {
  const BlastShipPalette({
    required this.body,
    required this.bodyMid,
    required this.bodyDeep,
    required this.rim,
    required this.panel,
    required this.panelDeep,
    required this.cockpit,
    required this.accent,
    required this.metal,
    required this.metalLight,
  });

  final Color body;
  final Color bodyMid;
  final Color bodyDeep;
  final Color rim;
  final Color panel;
  final Color panelDeep;
  final Color cockpit;
  final Color accent;
  final Color metal;
  final Color metalLight;
}

/// 统一子弹原图（头部朝上、尾迹朝下；Transform.rotate 的 0 = 朝上）
class BlastBulletView extends StatelessWidget {
  const BlastBulletView({
    super.key,
    this.width = 18,
    this.height = 36,
  });

  static const assetPath = 'assets/games/blast/bullet.png';

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Image.asset(
        assetPath,
        width: width,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}

/// 圆形战舰：中间放用户头像，整舰可随瞄准角度旋转
class BlastShipView extends StatelessWidget {
  const BlastShipView({
    super.key,
    required this.skin,
    this.avatarId,
    this.avatarPath,
    this.avatarUrl,
    this.barrelAngle = 0,
    this.size = 100,
  });

  final BlastShipSkin skin;
  final String? avatarId;
  final String? avatarPath;
  final String? avatarUrl;
  final double barrelAngle;
  final double size;

  @override
  Widget build(BuildContext context) {
    final avatarSize = size * 0.34;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Transform.rotate(
            angle: barrelAngle,
            child: CustomPaint(
              size: Size.square(size),
              painter: BlastShipPainter(palette: skin.palette),
            ),
          ),
          // 头像保持正向；船体略下移给枪头留位，头像跟着对齐驾驶舱
          Transform.translate(
            offset: Offset(0, size * 0.04),
            child: ProfileAvatar(
              avatarId: avatarId,
              avatarPath: avatarPath,
              avatarUrl: avatarUrl,
              size: avatarSize,
            ),
          ),
        ],
      ),
    );
  }
}

class BlastShipPainter extends CustomPainter {
  BlastShipPainter({required this.palette});

  final BlastShipPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    // 船体略缩小，给顶部枪头留出伸出空间
    final c = Offset(s / 2, s / 2 + s * 0.04);
    final r = s * 0.42;

    // 投影
    canvas.drawCircle(
      c.translate(0, s * 0.025),
      r,
      Paint()
        ..color = palette.rim.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    // 外环船体
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.2, -0.3),
          radius: 1.1,
          colors: [palette.body, palette.bodyMid, palette.bodyDeep],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.045
        ..color = palette.rim,
    );

    // 中心蛋形深色装甲（向后收尖）
    final egg = Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(c.dx, c.dy + s * 0.02),
          width: s * 0.58,
          height: s * 0.68,
        ),
      );
    canvas.drawPath(
      egg,
      Paint()..color = palette.bodyDeep.withValues(alpha: 0.55),
    );

    // 驾驶舱浅色底（头像背后）
    canvas.drawCircle(
      c,
      s * 0.2,
      Paint()..color = palette.cockpit,
    );

    // 粉色弧形「帽檐」
    final visor = Path()
      ..addArc(
        Rect.fromCenter(
          center: Offset(c.dx, c.dy - s * 0.02),
          width: s * 0.42,
          height: s * 0.36,
        ),
        -math.pi * 0.85,
        math.pi * 0.7,
      );
    canvas.drawPath(
      visor,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.055
        ..strokeCap = StrokeCap.round
        ..color = palette.accent,
    );

    // 左右推进舱（先画，枪头盖在最前）
    _drawSidePod(canvas, s, c, left: true);
    _drawSidePod(canvas, s, c, left: false);

    // 顶部灰色枪头：明显伸出船体外缘（对齐原图）
    final gunBaseTop = c.dy - r + s * 0.01;
    final gun = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        c.dx - s * 0.055,
        gunBaseTop - s * 0.13,
        c.dx + s * 0.055,
        gunBaseTop + s * 0.04,
      ),
      Radius.circular(s * 0.018),
    );
    canvas.drawRRect(
      gun,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.metalLight, palette.metal],
        ).createShader(gun.outerRect),
    );
    // 枪口亮边
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          c.dx - s * 0.04,
          gunBaseTop - s * 0.13,
          c.dx + s * 0.04,
          gunBaseTop - s * 0.08,
        ),
        Radius.circular(s * 0.01),
      ),
      Paint()..color = const Color(0xFFB8C0C8),
    );
    // 枪座固定在船体上的小台
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx, gunBaseTop + s * 0.02),
          width: s * 0.14,
          height: s * 0.05,
        ),
        Radius.circular(s * 0.012),
      ),
      Paint()..color = palette.metal,
    );

    // 底部双尾翼
    for (final sign in [-1.0, 1.0]) {
      final bar = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx + sign * s * 0.065, c.dy + r * 0.58),
          width: s * 0.055,
          height: s * 0.18,
        ),
        Radius.circular(s * 0.03),
      );
      canvas.drawRRect(bar, Paint()..color = palette.panel);
      canvas.drawCircle(
        Offset(c.dx + sign * s * 0.065, c.dy + r * 0.68),
        s * 0.028,
        Paint()..color = palette.accent,
      );
    }

    // 头像描边环
    canvas.drawCircle(
      c,
      s * 0.195,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.016
        ..color = Colors.white.withValues(alpha: 0.65),
    );
  }

  void _drawSidePod(Canvas canvas, double s, Offset c, {required bool left}) {
    final sign = left ? -1.0 : 1.0;
    final cx = c.dx + sign * s * 0.29;
    final cy = c.dy + s * 0.02;

    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy),
        width: s * 0.125,
        height: s * 0.46,
      ),
      Radius.circular(s * 0.06),
    );
    canvas.drawRRect(body, Paint()..color = palette.panel);
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = palette.bodyDeep.withValues(alpha: 0.4),
    );

    // 中段深色 + 两个小窗
    final mid = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy + s * 0.01),
        width: s * 0.08,
        height: s * 0.16,
      ),
      Radius.circular(s * 0.025),
    );
    canvas.drawRRect(mid, Paint()..color = palette.panelDeep);
    for (final dy in [-0.035, 0.035]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy + s * dy),
          width: s * 0.045,
          height: s * 0.028,
        ),
        Paint()..color = palette.bodyDeep.withValues(alpha: 0.55),
      );
    }

    // 粉帽
    canvas.drawCircle(
      Offset(cx, cy - s * 0.2),
      s * 0.048,
      Paint()..color = palette.accent,
    );

    // 灰喷嘴
    final nozzle = Path()
      ..moveTo(cx - s * 0.048, cy + s * 0.19)
      ..lineTo(cx + s * 0.048, cy + s * 0.19)
      ..lineTo(cx + s * 0.06, cy + s * 0.27)
      ..lineTo(cx - s * 0.06, cy + s * 0.27)
      ..close();
    canvas.drawPath(nozzle, Paint()..color = palette.metal);
  }

  @override
  bool shouldRepaint(covariant BlastShipPainter oldDelegate) =>
      oldDelegate.palette != palette;
}
