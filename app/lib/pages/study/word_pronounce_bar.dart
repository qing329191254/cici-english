import 'package:flutter/material.dart';

import '../../data/demo_words.dart';
import '../../theme/app_theme.dart';
import 'study_audio.dart';

/// 词条示范音：单词 / 短语 / 句子均可对比英 / 美 / 全球。
class EntryPronounceControl extends StatelessWidget {
  const EntryPronounceControl({
    super.key,
    required this.text,
    this.kind = WordEntryKind.word,
    this.compact = false,
  });

  final String text;
  final WordEntryKind kind;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // kind 保留给调用方语义；单词 / 短语 / 句子统一三档口音。
    assert(kind == WordEntryKind.word ||
        kind == WordEntryKind.phrase ||
        kind == WordEntryKind.sentence);
    return WordPronounceBar(word: text, compact: compact);
  }
}

/// 使用「我的」里默认音色播一次。
class DefaultSpeakButton extends StatelessWidget {
  const DefaultSpeakButton({
    super.key,
    required this.text,
    this.filled = true,
  });

  final String text;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return Center(
        child: IconButton.filledTonal(
          onPressed: () => showDemoPronunciation(context, word: text),
          icon: const Icon(Icons.volume_up_rounded),
        ),
      );
    }
    return IconButton(
      onPressed: () => showDemoPronunciation(context, word: text),
      icon: const Icon(Icons.volume_up_rounded, color: AppTheme.primary),
    );
  }
}

/// 单词示范音对比：英 / 美 / 全球（默认性别在「我的 → 设置」）。
class WordPronounceBar extends StatelessWidget {
  const WordPronounceBar({
    super.key,
    required this.word,
    this.compact = false,
  });

  final String word;
  final bool compact;

  Future<void> _play(BuildContext context, String accent) {
    return showDemoPronunciation(context, word: word, accent: accent);
  }

  @override
  Widget build(BuildContext context) {
    final gap = compact ? 6.0 : 8.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        _PronounceChip(
          label: '英',
          compact: compact,
          onTap: () => _play(context, '英式'),
        ),
        SizedBox(width: gap),
        _PronounceChip(
          label: '美',
          compact: compact,
          onTap: () => _play(context, '美式'),
        ),
        SizedBox(width: gap),
        _PronounceChip(
          label: '全球',
          compact: compact,
          onTap: () => _play(context, '全球'),
        ),
      ],
    );
  }
}

class _PronounceChip extends StatelessWidget {
  const _PronounceChip({
    required this.label,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 6 : 8,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF2FF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.volume_up_rounded,
              size: compact ? 14 : 16,
              color: AppTheme.primary,
            ),
            SizedBox(width: compact ? 3 : 4),
            Text(
              label,
              style: TextStyle(
                color: AppTheme.primary,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 12 : 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
