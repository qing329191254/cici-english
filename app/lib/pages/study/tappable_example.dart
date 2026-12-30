import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'study_audio.dart';

/// 英文例句 + 中文翻译，各自可点喇叭播报。
class TappableExampleEn extends StatelessWidget {
  const TappableExampleEn({
    super.key,
    required this.text,
    this.zh,
  });

  final String text;
  final String? zh;

  @override
  Widget build(BuildContext context) {
    final en = text.trim();
    if (en.isEmpty) return const SizedBox.shrink();
    final zhText = zh?.trim() ?? '';

    return Column(
      children: [
        _ExampleSpeakRow(
          text: en,
          iconColor: AppTheme.primary,
          textStyle: const TextStyle(
            fontSize: 14,
            height: 1.4,
            fontWeight: FontWeight.w600,
          ),
          onSpeak: () => showDemoPronunciation(context, word: en, asEntry: false),
        ),
        if (zhText.isNotEmpty) ...[
          const SizedBox(height: 2),
          _ExampleSpeakRow(
            text: zhText,
            iconColor: AppTheme.muted,
            textStyle: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.muted,
            ),
            onSpeak: () => showZhPronunciation(context, text: zhText),
          ),
        ],
      ],
    );
  }
}

class _ExampleSpeakRow extends StatelessWidget {
  const _ExampleSpeakRow({
    required this.text,
    required this.iconColor,
    required this.textStyle,
    required this.onSpeak,
  });

  final String text;
  final Color iconColor;
  final TextStyle textStyle;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    // 用独立 GestureDetector 抢占点击，避免冒泡到闪卡翻面。
    return GestureDetector(
      onTap: onSpeak,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.volume_up_rounded,
                size: 18,
                color: iconColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                textAlign: TextAlign.left,
                style: textStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
