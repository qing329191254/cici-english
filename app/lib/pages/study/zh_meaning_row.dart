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

/// 闪卡插图：有 URL 才显示。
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
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 220),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.network(
          trimmed,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Container(
            height: 88,
            width: 120,
            alignment: Alignment.center,
            color: const Color(0xFFF2F5FA),
            child: const Icon(Icons.broken_image_outlined, color: AppTheme.muted),
          ),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Container(
              height: 88,
              width: 120,
              alignment: Alignment.center,
              color: const Color(0xFFF2F5FA),
              child: const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
        ),
      ),
    );
  }
}
