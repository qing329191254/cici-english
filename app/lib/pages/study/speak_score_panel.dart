import 'package:flutter/material.dart';

import '../../services/speech_eval_service.dart';
import '../../theme/app_theme.dart';

class SpeakScorePanel extends StatelessWidget {
  const SpeakScorePanel({
    super.key,
    required this.overall,
    this.phonemes = const [],
  });

  final int overall;
  final List<SpeechPhonemeScore> phonemes;

  Color get _scoreColor {
    if (overall >= 85) return const Color(0xFF4EBEB2);
    if (overall >= 60) return const Color(0xFFF0A85C);
    return const Color(0xFFF07A9F);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 92,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 78,
                height: 78,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 78,
                      height: 78,
                      child: CircularProgressIndicator(
                        value: (overall.clamp(0, 100)) / 100,
                        strokeWidth: 7,
                        backgroundColor: const Color(0xFFEAF2FF),
                        color: _scoreColor,
                      ),
                    ),
                    Text(
                      '$overall',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: _scoreColor,
                        height: 1,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '我的发音',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: phonemes.isEmpty
              ? const Text(
                  '暂无音素明细',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                )
              : SizedBox(
                  height: 118,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: phonemes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      return _PhonemeBar(phone: phonemes[index]);
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _PhonemeBar extends StatelessWidget {
  const _PhonemeBar({required this.phone});

  final SpeechPhonemeScore phone;

  Color get _color {
    if (phone.error || phone.score < 60) return const Color(0xFFF07A9F);
    if (phone.score < 80) return const Color(0xFFF0A85C);
    return const Color(0xFF4EBEB2);
  }

  @override
  Widget build(BuildContext context) {
    final ratio = (phone.score.clamp(0, 100)) / 100;
    return SizedBox(
      width: 28,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackH = constraints.maxHeight;
                final fillH =
                    (trackH * (ratio <= 0 ? 0.04 : ratio)).clamp(3.0, trackH);
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 18,
                    height: trackH,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2F8),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: 18,
                      height: fillH,
                      decoration: BoxDecoration(
                        color: _color,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            phone.displayLabel,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _color,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}
