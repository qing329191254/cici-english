import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'study_audio.dart';

/// 英文例句：点喇叭用「我的」默认音色播放。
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
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDemoPronunciation(context, word: en),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      en,
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (zhText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            zhText,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.muted,
            ),
          ),
        ],
      ],
    );
  }
}
