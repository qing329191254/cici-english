import 'package:flutter/material.dart';

/// 星词突击陨石上的英文：放不下时缩小字号，保证完整显示。
/// 单个单词保持一行；短语优先在空格处换行，最多两行。
class BlastTargetLabel extends StatelessWidget {
  const BlastTargetLabel({
    super.key,
    required this.text,
    required this.width,
    required this.fontSize,
  });

  final String text;
  final double width;
  final double fontSize;

  static final Map<String, double> _cache = {};

  static const _base = TextStyle(
    color: Colors.white,
    fontWeight: FontWeight.w900,
    height: 1.1,
    shadows: [
      Shadow(color: Color(0xEE000000), blurRadius: 6),
      Shadow(color: Color(0x88000000), blurRadius: 2, offset: Offset(0, 1)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context)
        .style
        .merge(_base)
        .copyWith(fontSize: fontSize);
    final scaler = MediaQuery.textScalerOf(context);
    final tokens = text.trim().split(RegExp(r'\s+'));
    final lines = tokens.length > 1 ? 2 : 1;
    final key = '$text|$width|$fontSize|${style.fontFamily}|'
        '${style.letterSpacing}|${scaler.scale(fontSize)}';
    if (_cache.length > 500) _cache.clear();
    final fitted = _cache[key] ??= _fit(style, scaler, tokens, lines);
    return SizedBox(
      width: width,
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: lines,
        softWrap: lines > 1,
        overflow: TextOverflow.visible,
        style: style.copyWith(fontSize: fitted),
      ),
    );
  }

  double _fit(
    TextStyle style,
    TextScaler scaler,
    List<String> tokens,
    int lines,
  ) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    );
    void layout(String value, double size, [double maxWidth = double.infinity]) {
      painter.text = TextSpan(text: value, style: style.copyWith(fontSize: size));
      painter.layout(maxWidth: maxWidth);
    }

    // 留一点余量，避免取整后被挤到下一行。
    final room = width - 1;
    var size = fontSize;
    for (final token in tokens) {
      layout(token, size);
      // 字间距不随字号缩放，缩小后再量一次。
      while (painter.width > room && size > 1) {
        size *= room / painter.width * 0.99;
        layout(token, size);
      }
    }
    if (lines > 1) {
      layout(text, size, room);
      while (painter.computeLineMetrics().length > lines && size > 1) {
        size *= 0.95;
        layout(text, size, room);
      }
    }
    painter.dispose();
    return size;
  }
}
