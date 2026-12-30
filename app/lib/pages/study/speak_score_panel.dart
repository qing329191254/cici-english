import 'package:flutter/material.dart';

import '../../services/speak_pass_score.dart';
import '../../services/speech_eval_service.dart';
import '../../theme/app_theme.dart';

/// 跟读分数颜色：达到过关分为绿，否则为红。
Color speakScoreColor(bool passed) =>
    passed ? const Color(0xFF4EBEB2) : const Color(0xFFF07A9F);

class SpeakScorePanel extends StatelessWidget {
  const SpeakScorePanel({
    super.key,
    required this.overall,
    this.phonemes = const [],
    this.passScore,
  });

  final int overall;
  final List<SpeechPhonemeScore> phonemes;
  /// 不传时用当前的跟读过关分。
  final int? passScore;

  @override
  Widget build(BuildContext context) {
    final pass = passScore ?? SpeakPassScore.instance.value;
    final scoreColor = speakScoreColor(overall >= pass);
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
                        color: scoreColor,
                      ),
                    ),
                    Text(
                      '$overall',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: scoreColor,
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
                      return _PhonemeBar(phone: phonemes[index], passScore: pass);
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// 录音质量不合格时的重录提示。
class SpeakQualityHint extends StatelessWidget {
  const SpeakQualityHint({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1E6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Color(0xFFC9782E),
          fontSize: 14,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
      ),
    );
  }
}

class _PhonemeBar extends StatelessWidget {
  const _PhonemeBar({required this.phone, required this.passScore});

  final SpeechPhonemeScore phone;
  final int passScore;

  Color get _color => speakScoreColor(!phone.error && phone.score >= passScore);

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
