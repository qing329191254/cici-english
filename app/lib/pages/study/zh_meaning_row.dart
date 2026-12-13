import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'study_audio.dart';

/// 中文释义 + 喇叭（点按播报中文）。
class ZhMeaningRow extends StatelessWidget {
  const ZhMeaningRow({
    super.key,
    required this.zh,
    this.fontSize = 22,
    this.textAlign = TextAlign.center,
    this.compact = false,
  });

  final String zh;
  final double fontSize;
  final TextAlign textAlign;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = zh.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final align = switch (textAlign) {
      TextAlign.left || TextAlign.start => MainAxisAlignment.start,
      TextAlign.right || TextAlign.end => MainAxisAlignment.end,
      _ => MainAxisAlignment.center,
    };
    return Row(
      mainAxisAlignment: align,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            text,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: AppTheme.primary,
              height: 1.35,
            ),
          ),
        ),
        SizedBox(width: compact ? 4 : 8),
        IconButton(
          tooltip: '听中文',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(
            width: compact ? 32 : 36,
            height: compact ? 32 : 36,
          ),
          onPressed: () => showZhPronunciation(context, text: text),
          icon: Icon(
            Icons.volume_up_rounded,
            size: compact ? 20 : 22,
            color: AppTheme.primary,
          ),
        ),
      ],
    );
  }
}

/// 闪卡插图：有 URL 才显示。固定高度占位，避免加载完成后把下面内容顶抖。
class WordFlashImage extends StatelessWidget {
  const WordFlashImage({
    super.key,
    required this.url,
    this.maxHeight = 160,
  });

  final String url;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    // 只锁高度、不铺灰底：竖图左右透明，不会再露出“阴影条”。
    return SizedBox(
      height: maxHeight,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 220),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              trimmed,
              height: maxHeight,
              fit: BoxFit.contain,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => SizedBox(
                height: maxHeight,
                width: 120,
                child: const Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: AppTheme.muted,
                  ),
                ),
              ),
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return SizedBox(
                  height: maxHeight,
                  width: 120,
                  child: const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
